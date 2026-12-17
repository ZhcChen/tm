import AppKit
import Combine

enum AgentKind: String {
    case claude = "Claude"
    case codex = "Codex"
    case opencode = "OpenCode"
    case none = ""
}

enum AgentState: Equatable {
    case running        // 正在执行
    case doneUnseen     // 刚完成，还没去看
    case idle           // 空闲 / 等待输入
    case shell          // 没有 agent 的普通终端
}

struct TermItem: Identifiable, Equatable {
    let id: String          // tty，标签页生命周期内稳定
    var windowID: Int
    var tabIndex: Int
    var project: String     // 窗口标题第一段（通常是目录名）
    var title: String       // agent 写入的会话标题（去掉状态符号）
    var agent: AgentKind
    var state: AgentState
    var since: Date         // 进入当前状态的时间
    var isFront: Bool       // 是否是 Terminal 最前窗口的当前标签页
}

@MainActor
final class StatusModel: ObservableObject {
    @Published private(set) var items: [TermItem] = []
    @Published private(set) var lastError: String?
    @Published var showShells = false
    /// 最近一次完成事件，用于灵动岛短暂展开提示。
    @Published private(set) var flash: TermItem?

    private var timer: Timer?
    private var polling = false
    private var firstPoll = true
    /// 连续判定为“非运行”的次数，用于防抖（工具调用间隙标题会短暂变化）。
    private var idleStreak: [String: Int] = [:]
    private var flashTask: Task<Void, Never>?

    var visibleItems: [TermItem] {
        let list = showShells ? items : items.filter { $0.agent != .none }
        return list.sorted { a, b in
            if a.state.rank != b.state.rank { return a.state.rank < b.state.rank }
            return a.since > b.since
        }
    }
    var runningCount: Int { items.filter { $0.state == .running }.count }
    var doneCount: Int { items.filter { $0.state == .doneUnseen }.count }
    var agentCount: Int { items.filter { $0.agent != .none }.count }

    func start(interval: TimeInterval = 1.5) {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func open(_ item: TermItem) {
        markSeen(item.id)
        TerminalProbe.focus(windowID: item.windowID, tabIndex: item.tabIndex)
    }

    func markAllSeen() {
        for i in items.indices where items[i].state == .doneUnseen {
            items[i].state = .idle
        }
    }

    private func markSeen(_ id: String) {
        if let i = items.firstIndex(where: { $0.id == id }), items[i].state == .doneUnseen {
            items[i].state = .idle
        }
    }

    private func poll() {
        guard !polling else { return }
        polling = true
        Task.detached(priority: .utility) {
            let result = TerminalProbe.snapshot()
            await MainActor.run {
                self.polling = false
                switch result {
                case .success(let snaps):
                    self.lastError = nil
                    self.apply(snaps)
                case .failure(let e):
                    if self.lastError != e.localizedDescription { NSLog("TermIsland probe error: %@", e.localizedDescription) }
                    self.lastError = e.localizedDescription
                }
            }
        }
    }

    private func apply(_ snaps: [TabSnapshot]) {
        let now = Date()
        let terminalFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Terminal"
        let old = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var next: [TermItem] = []
        var completed: [TermItem] = []

        for s in snaps {
            let agent = Self.detectAgent(s.procs)
            let runningNow = agent != .none && Self.isRunning(agent: agent, title: s.title, tail: s.tail)
            let isFront = terminalFront && s.widx == 1 && s.selected && !s.mini
            let prev = old[s.tty]

            var state: AgentState
            if agent == .none {
                state = .shell
                idleStreak[s.tty] = nil
            } else if runningNow {
                state = .running
                idleStreak[s.tty] = 0
            } else {
                let streak = (idleStreak[s.tty] ?? 0) + 1
                idleStreak[s.tty] = streak
                switch prev?.state {
                case .running where streak < 2:
                    state = .running            // 防抖：连续两次空闲才算完成
                case .running:
                    state = isFront ? .idle : .doneUnseen
                case .doneUnseen:
                    state = isFront ? .idle : .doneUnseen
                default:
                    state = .idle
                }
            }

            let since = (prev?.state == state) ? prev!.since : now
            let item = TermItem(
                id: s.tty, windowID: s.wid, tabIndex: s.ti,
                project: Self.project(from: s.wname),
                title: Self.cleanTitle(s.title),
                agent: agent, state: state, since: since, isFront: isFront)
            if !firstPoll, prev?.state == .running, state == .doneUnseen {
                completed.append(item)
            }
            next.append(item)
        }

        let alive = Set(next.map(\.id))
        idleStreak = idleStreak.filter { alive.contains($0.key) }
        items = next
        firstPoll = false

        if let c = completed.first {
            NSSound(named: "Glass")?.play()
            showFlash(c)
        }
    }

    private func showFlash(_ item: TermItem) {
        flashTask?.cancel()
        flash = item
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self.flash = nil }
        }
    }

    // MARK: - 判定规则

    static func detectAgent(_ procs: [String]) -> AgentKind {
        if procs.contains("claude") { return .claude }
        if procs.contains("codex") { return .codex }
        if procs.contains("opencode") { return .opencode }
        return .none
    }

    private static let spinnerScalars: Set<Unicode.Scalar> = ["◐", "◓", "◑", "◒"]

    /// 运行中判定：
    /// - 三种 agent 运行时，底部提示区都会出现 "esc to interrupt" / "esc interrupt"。
    /// - Claude Code 另外会在标题前放转圈字符（◐◓◑◒ 或盲文点阵），空闲时是 ✳。
    static func isRunning(agent: AgentKind, title: String, tail: [String]) -> Bool {
        let footer = tail.suffix(8).joined(separator: "\n").lowercased()
        if footer.contains("esc to interrupt") || footer.contains("esc interrupt") {
            return true
        }
        if agent == .claude, let first = title.unicodeScalars.first {
            if spinnerScalars.contains(first) { return true }
            if (0x2800...0x28FF).contains(first.value) && first.value != 0x2800 { return true }
        }
        return false
    }

    static func project(from windowName: String) -> String {
        let first = windowName.components(separatedBy: " — ").first ?? windowName
        return first.trimmingCharacters(in: .whitespaces)
    }

    static func cleanTitle(_ title: String) -> String {
        var t = Substring(title)
        while let c = t.unicodeScalars.first,
              spinnerScalars.contains(c) || c == "✳" || (0x2800...0x28FF).contains(c.value) || c == " " {
            t = t.dropFirst()
        }
        if t.hasPrefix("OC | ") { t = t.dropFirst(5) }
        return String(t)
    }
}

extension AgentState {
    var rank: Int {
        switch self {
        case .doneUnseen: return 0
        case .running: return 1
        case .idle: return 2
        case .shell: return 3
        }
    }
}
