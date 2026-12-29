import Foundation

/// 一个 Terminal.app 标签页的原始快照。
struct TabSnapshot: Decodable {
    let wid: Int          // window id
    let widx: Int         // window index（1 = 最前）
    let wname: String     // 窗口标题，形如 "目录 — 自定义标题 — 进程 — 尺寸"
    let mini: Bool        // 是否最小化
    let ti: Int           // tab index，从 1 开始
    let tty: String
    let title: String     // tab 的 custom title（agent 写入的标题）
    var procs: [String]
    let selected: Bool
    let tail: [String]    // 屏幕末尾若干非空行（仅 agent 标签页）
}

/// 通过 JXA 读取 Terminal.app 的窗口与标签页状态。只读，不改变终端。
enum TerminalProbe {
    /// Bun 脚本的进程名是 `bun`/`bunx`，读取尾部文字时也要覆盖；随后再用参数确认是不是 omp。
    private static let contentNames = AgentProcessProbe.contentTriggerNames

    /// 批量读取：每项属性一次 Apple Event 取回所有窗口 / 标签页（嵌套数组），
    /// 比逐个标签页读取快一个数量级（23 个终端约 1.8s → 0.15s）。
    /// - 单个异常标签页（例如 Terminal.app 对某标签页 contents() 抛 -10000）时，
    ///   仅降级为逐个读取 agent 标签页的 contents，不拖垮整批结果。
    /// - 读取途中有窗口开关导致各数组长度不一致时返回 "MISMATCH"，由调用方退回逐个读取。
    private static let batchScript = """
    (() => {
      const T = Application('Terminal');
      if (!T.running()) return '[]';
      const agents = [\(contentNames.map { "'\($0)'" }.joined(separator: ","))];
      const W = T.windows;
      const ids = W.id(), names = W.name(), idx = W.index(), mini = W.miniaturized();
      const ttys = W.tabs.tty(), titles = W.tabs.customTitle(), procs = W.tabs.processes(), sel = W.tabs.selected();
      const n = ids.length;
      if ([names, idx, mini, ttys, titles, procs, sel].some(a => a.length !== n)) return 'MISMATCH';
      for (let i = 0; i < n; i++) {
        if (!Array.isArray(ttys[i])) return 'MISMATCH';
        const m = ttys[i].length;
        if ([titles[i], procs[i], sel[i]].some(a => !Array.isArray(a) || a.length !== m)) return 'MISMATCH';
      }
      const needContents = procs.some(ws => ws.some(p => Array.isArray(p) && p.some(x => agents.includes(x))));
      let contents = null;
      let bulkContentsFailed = false;
      if (needContents) {
        try {
          contents = W.tabs.contents();
          if (!Array.isArray(contents) || contents.length !== n
              || contents.some((c, i) => !Array.isArray(c) || c.length !== ttys[i].length)) {
            bulkContentsFailed = true;
          }
        } catch (e) {
          bulkContentsFailed = true;
        }
      }
      const out = [];
      for (let i = 0; i < n; i++) {
        if (typeof ids[i] !== 'number') continue;
        for (let j = 0; j < ttys[i].length; j++) {
          if (typeof ttys[i][j] !== 'string') continue;
          const p = Array.isArray(procs[i][j]) ? procs[i][j] : [];
          const isAgent = p.some(x => agents.includes(x));
          let tail = [];
          if (isAgent) {
            let raw = null;
            if (!bulkContentsFailed && contents) {
              raw = contents[i][j];
            } else {
              try { raw = T.windows.byId(ids[i]).tabs.at(j).contents(); } catch (e) { raw = null; }
            }
            if (typeof raw === 'string') {
              tail = raw.split('\\n').filter(l => l.trim().length).slice(-10);
            }
          }
          out.push({ wid: ids[i], widx: Number(idx[i] || 0), wname: typeof names[i] === 'string' ? names[i] : '',
                     mini: Boolean(mini[i]), ti: j + 1, tty: ttys[i][j],
                     title: typeof titles[i][j] === 'string' ? titles[i][j] : '', procs: p,
                     selected: Boolean(sel[i][j]), tail });
        }
      }
      return JSON.stringify(out);
    })()
    """

    /// 逐个标签页读取（慢，但对读取途中窗口开关更稳），仅作批量读取失败时的兜底。
    private static let script = """
    (() => {
      const T = Application('Terminal');
      if (!T.running()) return '[]';
      const agents = [\(contentNames.map { "'\($0)'" }.joined(separator: ","))];
      const out = [];
      const wins = T.windows();
      for (let i = 0; i < wins.length; i++) {
        const w = wins[i];
        let wid, wname, widx, mini, tabs;
        try {
          wid = w.id(); wname = w.name(); widx = w.index(); mini = w.miniaturized(); tabs = w.tabs();
        } catch (e) { continue; }
        for (let j = 0; j < tabs.length; j++) {
          const t = tabs[j];
          try {
            const procs = t.processes();
            const isAgent = procs.some(p => agents.includes(p));
            let tail = [];
            if (isAgent) {
              try {
                const lines = (t.contents() || '').split('\\n').filter(l => l.trim().length);
                tail = lines.slice(-10);
              } catch (e) { tail = []; }
            }
            out.push({ wid, widx, wname, mini, ti: j + 1, tty: t.tty(),
                       title: t.customTitle() || '', procs, selected: t.selected(), tail });
          } catch (e) {}
        }
      }
      return JSON.stringify(out);
    })()
    """

    static func isPermissionError(_ message: String) -> Bool {
        message.contains("-1743") || message.contains("Not authorized") || message.contains("不允许")
    }

    /// 同步执行，调用方需放在后台线程。
    static func snapshot() -> Result<[TabSnapshot], Error> {
        var output = runOSA(language: "JavaScript", source: batchScript, timeout: 15)
        switch output {
        case .success("MISMATCH"):
            output = runOSA(language: "JavaScript", source: script, timeout: 15)
        case .failure(let e) where !isPermissionError(e.localizedDescription):
            output = runOSA(language: "JavaScript", source: script, timeout: 15)
        default:
            break
        }
        switch output {
        case .failure(let e): return .failure(e)
        case .success(let text):
            do {
                let data = Data(text.utf8)
                var snaps = try JSONDecoder().decode([TabSnapshot].self, from: data)
                decorateOMP(&snaps)
                return .success(snaps)
            } catch {
                return .failure(error)
            }
        }
    }

    /// Bun 安装的 omp 在 Terminal 的 processes 里只显示 bun；按 tty 查一次完整参数，
    /// 确认后补上合成的 `omp` 进程名，后续状态判定与进程监听都走统一路径。
    private static func decorateOMP(_ snaps: inout [TabSnapshot]) {
        let runtimeTTYs = Set(
            snaps.filter { snap in
                snap.procs.contains(where: AgentProcessProbe.isBunRuntime)
            }.map { AgentProcessProbe.normalizeTTY($0.tty) }
        )
        guard !runtimeTTYs.isEmpty else { return }

        let ompTTYs = Set(
            AgentProcessProbe.onTTYs(runtimeTTYs)
                .filter(\.isOMP)
                .map(\.tty)
        )
        guard !ompTTYs.isEmpty else { return }

        for i in snaps.indices where ompTTYs.contains(AgentProcessProbe.normalizeTTY(snaps[i].tty)) {
            if !snaps[i].procs.contains("omp") { snaps[i].procs.append("omp") }
        }
    }

    /// 把指定窗口、标签页切到最前。
    static func focus(windowID: Int, tabIndex: Int) {
        let src = """
        tell application "Terminal"
            try
                set w to window id \(windowID)
                if miniaturized of w then set miniaturized of w to false
                set selected tab of w to tab \(tabIndex) of w
                set index of w to 1
                set frontmost of w to true
            end try
            activate
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runOSA(language: "AppleScript", source: src, timeout: 5)
        }
    }

    /// 在 Terminal.app 中新建一个前台窗口。
    static func newWindow() {
        let src = """
        tell application "Terminal"
            activate
            do script ""
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runOSA(language: "AppleScript", source: src, timeout: 5)
        }
    }

    struct OSAError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class DataBox: @unchecked Sendable {
        var data = Data()
    }

    private static func runOSA(language: String, source: String, timeout: TimeInterval = 15) -> Result<String, Error> {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", language, "-e", source]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err

        let exitSem = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exitSem.signal() }
        do { try p.run() } catch { return .failure(error) }

        // 并行读取双管道，防止 stderr/stdout 缓冲写满导致死锁。
        let outBox = DataBox(), errBox = DataBox()
        let readGroup = DispatchGroup()
        let outHandle = out.fileHandleForReading, errHandle = err.fileHandleForReading
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = outHandle.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = errHandle.readDataToEndOfFile()
            readGroup.leave()
        }

        if exitSem.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if exitSem.wait(timeout: .now() + 0.5) == .timedOut {
                kill(p.processIdentifier, SIGKILL)
                _ = exitSem.wait(timeout: .now() + 0.5)
            }
            _ = readGroup.wait(timeout: .now() + 0.5)
            return .failure(OSAError(message: "osascript 执行超时（\(Int(timeout))s）"))
        }

        _ = readGroup.wait(timeout: .now() + 1.0)
        if p.terminationStatus != 0 {
            return .failure(OSAError(message: String(decoding: errBox.data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return .success(String(decoding: outBox.data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
