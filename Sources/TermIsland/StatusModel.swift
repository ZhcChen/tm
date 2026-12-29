import AppKit
import Combine

enum AgentKind: String, CaseIterable {
    case claude = "Claude"
    case codex = "Codex"
    case opencode = "OpenCode"
    case omp = "Oh My Pi"
    case agy = "Antigravity"
    case none = ""

    var searchTerms: String {
        switch self {
        case .omp: return "Oh My Pi OMP omp"
        case .agy: return "Antigravity AGY agy"
        default: return rawValue
        }
    }
}

enum AgentState: Equatable, CaseIterable {
    case waiting        // 阻塞等待用户选择 / 授权确认
    case running        // 正在执行（前台回合进行中）
    case background     // 前台回合已结束，但仍有后台子代理 / 后台 shell 在跑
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
    var runStart: Date?     // 本轮（运行 + 后台）开始时间
    var turnEndedAt: Date?  // 本轮前台回合结束时间（之后进入后台运行）
    var bgDetail: String?   // 后台任务摘要，如 “1 shell”
    var unseen: Bool        // 回合结束后还没去看（仅后台运行时有意义）
    var isFront: Bool       // 是否是 Terminal 最前窗口的当前标签页
    var reason: String      // 判定依据（诊断用）
    var processes: [String]

    /// 需要你关注：等你处理、完成未看，或回合结束但还没看
    var needsAttention: Bool { state == .waiting || state == .doneUnseen || (state == .background && unseen) }

    var displayLabel: String {
        if state == .background && unseen { return "回合结束·未看" }
        return state.label
    }
}

/// 一轮“运行 → 全部结束”的记录。
struct CompletionRecord: Identifiable, Equatable {
    let id = UUID()
    let tty: String
    let windowID: Int
    let tabIndex: Int
    let project: String
    let title: String
    let agent: AgentKind
    let startedAt: Date
    let turnEndedAt: Date?      // 前台回合结束（有后台任务时才不同于 finishedAt）
    let finishedAt: Date        // 前台 + 后台全部结束
    var foregroundDuration: TimeInterval { (turnEndedAt ?? finishedAt).timeIntervalSince(startedAt) }
    var backgroundDuration: TimeInterval? { turnEndedAt.map { finishedAt.timeIntervalSince($0) } }
}

/// 灵动岛短暂展开的提示。
struct FlashEvent: Equatable {
    enum Kind: Equatable { case waiting, completed, turnEnded }
    let kind: Kind
    let item: TermItem
    let id = UUID()
}

@MainActor
final class StatusModel: ObservableObject {
    @Published private(set) var items: [TermItem] = []
    @Published private(set) var history: [CompletionRecord] = []   // 仅内存，最新在前
    @Published private(set) var lastError: String?
    @Published private(set) var lastPollAt: Date?
    @Published private(set) var lastPollDuration: TimeInterval = 0
    @Published private(set) var flash: FlashEvent?

    let settings = AppSettings.shared
    private var timer: Timer?
    private var polling = false
    private var firstPoll = true
    /// 连续判定为“非运行”的次数，用于防抖（工具调用间隙标题会短暂变化）。
    private var idleStreak: [String: Int] = [:]
    private var flashTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    var muted = false          // 自测时不发声、不监听进程
    private var pollAgain = false          // 读取进行中又有刷新请求，结束后立即再读一次
    private var watchKey = ""
    private var quickRecheck: DispatchWorkItem?
    private lazy var watcher = ProcessWatcher { [weak self] in
        // 进程退出后清空 watchKey，确保同一 tty 快速重启同名 agent 也会重新挂监听
        self?.watchKey = ""
        self?.poll()
    }
    var watchedProcessCount: Int { watcher.watchedCount }
    static let historyLimit = 500
    static let debugLog = ProcessInfo.processInfo.environment["TI_DEBUG_LOG"] == "1"
    static let waitingSound = "Ping"
    static let turnEndSound = "Tink"

    var visibleItems: [TermItem] {
        let list = settings.showShells ? items : items.filter { $0.agent != .none }
        return list.sorted(by: Self.order)
    }

    /// 排序：先按状态分组（需要关注 → 运行中 → 后台运行 → 空闲 → 普通终端），
    /// 组内按设置的方式排（默认目录名 A→Z），最后用 tty 兜底保证顺序稳定。
    static func order(_ a: TermItem, _ b: TermItem) -> Bool {
        order(a, b, mode: AppSettings.shared.sortMode)
    }

    static func order(_ a: TermItem, _ b: TermItem, mode: SortMode) -> Bool {
        if a.needsAttention != b.needsAttention { return a.needsAttention }
        if a.state.rank != b.state.rank { return a.state.rank < b.state.rank }
        switch mode {
        case .name:
            let c = a.project.localizedStandardCompare(b.project)
            if c != .orderedSame { return c == .orderedAscending }
        case .recent:
            if a.since != b.since { return a.since > b.since }
        case .longest:
            if a.since != b.since { return a.since < b.since }
        }
        return a.id < b.id
    }

    var waitingCount: Int { items.filter { $0.state == .waiting }.count }
    var runningCount: Int { items.filter { $0.state == .running }.count }
    var backgroundCount: Int { items.filter { $0.state == .background }.count }
    var doneCount: Int { items.filter { $0.state == .doneUnseen }.count }
    var turnEndUnseenCount: Int { items.filter { $0.state == .background && $0.unseen }.count }
    /// 需要查看的完成/回合结束总数（用于顶栏、底栏、侧栏与“全部标为已看”统一口径）
    var unseenDoneCount: Int { doneCount + turnEndUnseenCount }
    var agentCount: Int { items.filter { $0.agent != .none }.count }

    func start() {
        // 设置变化需要刷新界面
        settings.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        settings.$pollInterval
            .removeDuplicates()
            .sink { [weak self] v in self?.schedule(interval: v) }
            .store(in: &cancellables)
        poll()
    }

    private func schedule(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(0.5, interval), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func open(_ item: TermItem) {
        markSeen(item.id)
        dismissFlash()
        TerminalProbe.focus(windowID: item.windowID, tabIndex: item.tabIndex)
    }

    /// 立刻收起完成/回合结束提示条（点击提示后不等定时消失）。
    func dismissFlash() {
        flashTask?.cancel()
        flashTask = nil
        flash = nil
    }

    func open(_ record: CompletionRecord) {
        dismissFlash()
        if let item = items.first(where: { $0.id == record.tty }) {
            open(item)
        } else {
            TerminalProbe.focus(windowID: record.windowID, tabIndex: record.tabIndex)
        }
    }

    func markAllSeen() {
        for i in items.indices { Self.clearAttention(&items[i]) }
    }

    func clearHistory() { history.removeAll() }

    func refreshNow() { poll() }

    func markSeen(_ id: String) {
        if let i = items.firstIndex(where: { $0.id == id }) { Self.clearAttention(&items[i]) }
    }

    private static func clearAttention(_ item: inout TermItem) {
        if item.state == .doneUnseen { item.state = .idle }
        item.unseen = false
    }

    private func poll() {
        guard !polling else { pollAgain = true; return }
        polling = true
        Task.detached(priority: .utility) {
            let t0 = Date()
            let result = TerminalProbe.snapshot()
            let dt = Date().timeIntervalSince(t0)
            await MainActor.run {
                self.polling = false
                self.lastPollAt = Date()
                self.lastPollDuration = dt
                switch result {
                case .success(let snaps):
                    self.lastError = nil
                    self.apply(snaps)
                case .failure(let e):
                    if self.lastError != e.localizedDescription {
                        NSLog("TermIsland probe error: %@", e.localizedDescription)
                    }
                    self.lastError = e.localizedDescription
                }
                if self.pollAgain {
                    self.pollAgain = false
                    self.poll()
                }
            }
        }
    }

    /// 状态机：
    /// - 运行 → 后台运行：前台回合结束。没在看时标记“未看”并提醒一次（轻提示音）。
    /// - 运行/后台运行 → 空闲（连续两次）：本轮全部结束，记入完成记录。
    ///   若回合结束后已经看过，只记录不提醒；否则按“完成”提醒。
    func apply(_ snaps: [TabSnapshot]) {
        let now = Date()
        let terminalFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Terminal"
        let old = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var next: [TermItem] = []
        var waitingEvents: [TermItem] = []
        var completedEvents: [TermItem] = []
        var turnEndEvents: [TermItem] = []

        var seen = Set<String>()
        for s in snaps {
            // Terminal 偶尔会把同一标签页报两次，按 tty 去重
            guard seen.insert(s.tty).inserted else { continue }
            let agent = Self.detectAgent(s.procs)
            let verdict = agent == .none ? (Activity.idle, "无 agent 进程") : Self.judge(agent: agent, title: s.title, tail: s.tail)
            let isFront = terminalFront && s.widx == 1 && s.selected && !s.mini
            let prev = old[s.tty]
            let prevActive = prev?.state.isActive == true

            var state: AgentState
            if agent == .none {
                state = .shell
                idleStreak[s.tty] = nil
            } else if verdict.0 == .waiting {
                state = .waiting
                idleStreak[s.tty] = 0
            } else if verdict.0 == .running {
                state = .running
                idleStreak[s.tty] = 0
            } else if verdict.0 == .background {
                state = .background
                idleStreak[s.tty] = 0
            } else {
                let streak = (idleStreak[s.tty] ?? 0) + 1
                idleStreak[s.tty] = streak
                switch prev?.state {
                case .some(let p) where p.isActive && streak < 2:
                    state = p                   // 防抖：连续两次空闲才算结束
                case .some(let p) where p.isActive:
                    // 回合结束后已经看过 → 安静结束；否则按完成提醒
                    let alreadySeen = p == .background && prev?.unseen == false
                    state = (isFront || alreadySeen) ? .idle : .doneUnseen
                case .doneUnseen:
                    state = isFront ? .idle : .doneUnseen
                default:
                    state = .idle
                }
            }

            let since = (prev?.state == state) ? prev!.since : now
            let runStart: Date? = state.isActive ? (prevActive ? (prev?.runStart ?? prev!.since) : now) : nil

            // 回合结束：运行 → 后台运行
            let turnJustEnded = !firstPoll && prev?.state == .running && state == .background
            var turnEndedAt: Date? = nil
            var unseen = false
            switch state {
            case .background:
                turnEndedAt = turnJustEnded ? now : (prev?.turnEndedAt ?? (prevActive ? nil : now))
                unseen = turnJustEnded ? !isFront : ((prev?.unseen ?? false) && !isFront)
            case .running:
                // 后台运行中又开始新回合：保留本轮已记的回合结束时间无意义，清空
                turnEndedAt = nil
            default:
                break
            }

            let item = TermItem(
                id: s.tty, windowID: s.wid, tabIndex: s.ti,
                project: Self.project(from: s.wname),
                title: Self.cleanTitle(s.title, agent: agent),
                agent: agent, state: state, since: since, runStart: runStart,
                turnEndedAt: turnEndedAt,
                bgDetail: state == .background ? Self.bgDetail(from: verdict.1) : nil,
                unseen: unseen, isFront: isFront,
                reason: verdict.1, processes: s.procs)

            if !firstPoll && prev?.state != .waiting && state == .waiting && !isFront {
                waitingEvents.append(item)
            }
            if turnJustEnded && unseen { turnEndEvents.append(item) }

            // 本轮全部结束（无论是否正在看着该终端，都记入历史）
            if !firstPoll, let prev, prev.state.isActive, state == .doneUnseen || state == .idle {
                history.insert(CompletionRecord(
                    tty: item.id, windowID: item.windowID, tabIndex: item.tabIndex,
                    project: item.project, title: item.title, agent: item.agent,
                    startedAt: prev.runStart ?? prev.since,
                    turnEndedAt: prev.state == .background ? prev.turnEndedAt : nil,
                    finishedAt: now), at: 0)
                if state == .doneUnseen { completedEvents.append(item) }
            }
            next.append(item)
        }

        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        let alive = Set(next.map(\.id))
        idleStreak = idleStreak.filter { alive.contains($0.key) }
        if Self.debugLog {
            let before = Set(items.filter { $0.agent != .none }.map(\.id))
            let after = Set(next.filter { $0.agent != .none }.map(\.id))
            if before != after {
                FileHandle.standardError.write(Data("TI \(Date().timeIntervalSince1970) agents=\(after.count) +\(after.subtracting(before).sorted()) -\(before.subtracting(after).sorted())\n".utf8))
            }
        }
        items = next
        firstPoll = false

        if !muted {
            // 终端集合或 agent 变化时，更新进程退出监听
            let key = next.map { "\($0.id)|\($0.agent.rawValue)" }.sorted().joined(separator: ",")
            if key != watchKey {
                watchKey = key
                watcher.update(ttys: Set(next.map(\.id)))
            }
            // 有终端处于「疑似结束」的防抖期时，0.4 秒后补读一次确认，不等下一轮轮询
            let pendingConfirm = next.contains { $0.state.isActive && (idleStreak[$0.id] ?? 0) == 1 }
            if pendingConfirm && quickRecheck == nil {
                let work = DispatchWorkItem { [weak self] in
                    self?.quickRecheck = nil
                    self?.poll()
                }
                quickRecheck = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
            }
        }

        // 等你处理优先于完成，完成优先于回合结束
        if let w = waitingEvents.first {
            if settings.playSound && !muted { NSSound(named: NSSound.Name(Self.waitingSound))?.play() }
            if settings.flashOnComplete { showFlash(FlashEvent(kind: .waiting, item: w)) }
        } else if let c = completedEvents.first {
            if settings.playSound && !muted { NSSound(named: NSSound.Name(settings.soundName))?.play() }
            if settings.flashOnComplete { showFlash(FlashEvent(kind: .completed, item: c)) }
        } else if let t = turnEndEvents.first, settings.notifyTurnEnd {
            if settings.playSound && !muted { NSSound(named: NSSound.Name(Self.turnEndSound))?.play() }
            if settings.flashOnComplete { showFlash(FlashEvent(kind: .turnEnded, item: t)) }
        }
    }

    private func showFlash(_ event: FlashEvent) {
        flashTask?.cancel()
        flash = event
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self.flash = nil }
        }
    }

    /// 从判定依据里取出后台任务摘要：「1 shell」「1 background terminal」。
    static func bgDetail(from reason: String) -> String? {
        guard let a = reason.firstIndex(of: "「"), let b = reason.lastIndex(of: "」"), a < b else { return nil }
        var s = String(reason[reason.index(after: a)..<b])
        if let r = s.range(of: " running") { s = String(s[..<r.lowerBound]) }
        if s.contains("to manage") { return "后台任务" }
        return s
    }

    // MARK: - 判定规则

    static func detectAgent(_ procs: [String]) -> AgentKind {
        if procs.contains("claude") { return .claude }
        if procs.contains("codex") { return .codex }
        if procs.contains("opencode") { return .opencode }
        if procs.contains("omp") { return .omp }
        if procs.contains("agy") { return .agy }
        return .none
    }

    private static let spinnerScalars: Set<Unicode.Scalar> = ["◐", "◓", "◑", "◒"]

    enum Activity { case waiting, running, background, idle }

    private enum OMPTitleState { case working, idle, attention, unknown }

    private struct OMPTitleInfo {
        let state: OMPTitleState
        let marker: String
        let label: String
    }

    /// 判定，返回（活动状态, 依据）：
    /// - 前台运行：底部出现 "esc to interrupt" / "esc interrupt"（各 agent 通用）；
    ///   Claude Code 另有标题转圈字符（◐◓◑◒ 或盲文点阵），空闲时是 ✳；
    ///   Oh My Pi 的标题为 `π <spinner> 会话`（运行）、`π > 会话`（空闲）、`π ! 会话`（等待用户）。
    /// - 后台运行：前台空闲，但底部状态栏还挂着后台任务：
    ///   Claude Code 形如 "· 1 shell · … · ↓ to manage"；Codex 形如 "1 background terminal running"；
    ///   Oh My Pi 显示 "Subagents · N running" 或状态栏的 agent/job 计数。
    static func judge(agent: AgentKind, title: String, tail: [String]) -> (Activity, String) {
        let footer = tail.suffix(8).joined(separator: "\n").lowercased()

        // OMP 的标题协议直接表达运行状态，优先于尾部文字，避免旧文字或标题前缀干扰。
        if agent == .omp, let info = parseOMPTitle(title) {
            switch info.state {
            case .working:
                return (.running, "OMP 标题状态为运行中（π \(info.marker)）")
            case .attention:
                return (.waiting, "OMP 标题状态为等待用户（π \(info.marker)）")
            case .idle:
                if let bg = backgroundSignal(agent: .omp, tail: tail) { return (.background, bg) }
                return (.idle, "OMP 标题状态为空闲（π \(info.marker)）")
            case .unknown:
                break
            }
        }

        // Antigravity CLI 状态栏：优先识别等待用户（⚑ N needs you），
        // 再判定运行中（esc to cancel；空闲时是 ? for shortcuts）。
        // 只查底部状态栏行，避免正文回复里提到该文案时误判。
        if agent == .agy {
            let statusText = agyStatusLines(tail).joined(separator: "\n")
            if let n = agyCount(matching: agyNeedsYouRegex, in: statusText) {
                return (.waiting, "底部状态栏含「\(n) needs you」")
            }
            if statusText.lowercased().contains("needs you") {
                return (.waiting, "底部状态栏含「needs you」")
            }
            if statusText.lowercased().contains("esc to cancel") {
                return (.running, "底部状态栏含「esc to cancel」")
            }
        }
        if footer.contains("esc to interrupt") { return (.running, "底部 8 行含「esc to interrupt」") }
        if footer.contains("esc interrupt") { return (.running, "底部 8 行含「esc interrupt」") }
        // Claude Code 与新版 Codex 都会在标题前放转圈字符
        if let first = title.unicodeScalars.first,
           spinnerScalars.contains(first) || (0x2801...0x28FF).contains(first.value) {
            return (.running, "标题前缀为转圈字符「\(first)」")
        }
        if agent == .omp, let working = ompWorkingTailSignal(tail) {
            return (.running, working)
        }
        if let bg = backgroundSignal(agent: agent, tail: tail) {
            return (.background, bg)
        }
        if agent == .claude, title.unicodeScalars.first == "✳" { return (.idle, "标题前缀为「✳」（空闲）") }
        return (.idle, "无运行信号")
    }

    private static let claudeBgRegex = try! NSRegularExpression(
        pattern: #"(?:^|·)\s*(\d+)\s+(shells?|agents?|tasks?|background tasks?|monitors?)\b"#)

    static func backgroundSignal(agent: AgentKind, tail: [String]) -> String? {
        // Claude Code 的状态栏总在屏幕最后一行，只看这一行，避免正文里的 “3 tasks” 之类误判
        let last = (tail.last ?? "").lowercased()
        switch agent {
        case .codex:
            if let line = tail.suffix(6).first(where: { $0.lowercased().contains("background terminal") }) {
                return "底部含「\(line.trimmingCharacters(in: .whitespaces).prefix(40))」"
            }
        case .claude:
            for line in last.split(separator: "\n") {
                let str = String(line)
                let range = NSRange(str.startIndex..., in: str)
                if let m = claudeBgRegex.firstMatch(in: str, range: range), let r = Range(m.range, in: str) {
                    let hit = str[r].trimmingCharacters(in: CharacterSet(charactersIn: "· "))
                    return "状态栏含后台任务「\(hit)」"
                }
            }
            if last.contains("to manage") { return "状态栏含「↓ to manage」" }
        case .omp:
            return ompBackgroundSignal(tail)
        case .agy:
            return agyBackgroundSignal(tail)
        case .opencode:
            return opencodeBackgroundSignal(tail)
        default:
            break
        }
        return nil
    }

    // MARK: - Oh My Pi

    /// 解析 OMP 的终端标题：`π <状态符> <会话名>`，支持 `tui.titlePrefix` 前缀。
    /// 关闭 `tui.titleState` 时标题是 `π: <会话名>`，此时只提取标签、不猜状态。
    private static func parseOMPTitle(_ title: String) -> OMPTitleInfo? {
        let scalars = Array(title.unicodeScalars)
        guard !scalars.isEmpty else { return nil }

        var i = 0
        while i < scalars.count {
            guard scalars[i] == "π" else { i += 1; continue }
            let atBoundary = i == 0 || CharacterSet.whitespaces.contains(scalars[i - 1])
            guard atBoundary else { i += 1; continue }

            if i + 1 == scalars.count {
                return OMPTitleInfo(state: .unknown, marker: "", label: "")
            }
            if scalars[i + 1] == ":" {
                let label = scalarString(scalars, from: i + 2)
                return OMPTitleInfo(state: .unknown, marker: ":", label: label)
            }
            guard scalars[i + 1] == " ", i + 2 < scalars.count else { i += 1; continue }

            let separator = scalars[i + 2]
            guard i + 3 == scalars.count || scalars[i + 3] == " " else { i += 1; continue }

            let state: OMPTitleState
            if separator == ">" {
                state = .idle
            } else if separator == "!" {
                state = .attention
            } else if spinnerScalars.contains(separator)
                        || (0x2801...0x28FF).contains(separator.value)
                        || ["○", "◔", "◕", "●", "-", "\\", "|", "/", ":"].contains(separator) {
                state = .working
            } else {
                i += 1
                continue
            }

            let label = i + 4 < scalars.count ? scalarString(scalars, from: i + 4) : ""
            return OMPTitleInfo(state: state, marker: String(separator), label: label)
        }
        return nil
    }

    private static func scalarString(_ scalars: [Unicode.Scalar], from index: Int) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars[index...])
        return String(view).trimmingCharacters(in: .whitespaces)
    }

    /// `tui.titleState=false` 或扩展覆盖标题时的兜底：识别 OMP 的工作行/取消提示。
    private static func ompWorkingTailSignal(_ tail: [String]) -> String? {
        for raw in tail.suffix(6) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "Working…" || line.contains("Compacting context…")
                || line.contains("(⎋ to cancel)") || line.contains("(󱊷 to cancel)")
                || line.contains("(Esc to cancel)") {
                return "底部含「\(line.prefix(48))」"
            }
            if line.hasPrefix("⎋ ") || line.hasPrefix("󱊷 ") {
                return "底部含工作提示「\(line.prefix(48))」"
            }
        }
        return nil
    }

    private static let agyNeedsYouRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(\d+)\s+needs\s+you\b"#)
    private static let agyTasksRegex = try! NSRegularExpression(
        pattern: #"(?i)(\d+)\s+tasks?(?:\(s\))?\s*·\s*/tasks"#)
    private static let agySubagentsRegex = try! NSRegularExpression(
        pattern: #"(?i)(\d+)\s+subagents?(?:\(s\))?\s*·\s*/agents"#)

    /// 提取 Antigravity CLI 最底部状态栏（最后一条横向分隔线之后的行），
    /// 避免聊天正文里引用 "esc to cancel" / "4 subagents · /agents" 时误判。
    private static func agyStatusLines(_ tail: [String]) -> ArraySlice<String> {
        if let sep = tail.lastIndex(where: { isHorizontalRule($0) }) {
            let after = tail.index(after: sep)
            if after < tail.endIndex { return tail[after...] }
        }
        return tail.suffix(2)
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count >= 8 && trimmed.unicodeScalars.allSatisfy { $0 == "─" }
    }

    private static func agyCount(matching regex: NSRegularExpression, in text: String) -> Int? {
        guard let hit = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(hit.range(at: 1), in: text),
              let n = Int(text[range]), n > 0 else { return nil }
        return n
    }

    /// Antigravity CLI 回合结束后，状态栏仍显示后台任务或子代理计数
    /// （如 "1 task(s) · /tasks"、"4 subagents · /agents"）；
    /// 仅剩定时器时显示 "Waiting for 1h timer · 59m left"。
    private static func agyBackgroundSignal(_ tail: [String]) -> String? {
        let statusText = agyStatusLines(tail).joined(separator: "\n")
        var parts: [String] = []
        if let n = agyCount(matching: agyTasksRegex, in: statusText) {
            parts.append("\(n) task\(n == 1 ? "" : "s")")
        }
        if let n = agyCount(matching: agySubagentsRegex, in: statusText) {
            parts.append("\(n) subagent\(n == 1 ? "" : "s")")
        }
        if !parts.isEmpty {
            return "底部后台任务「\(parts.joined(separator: " / "))」"
        }
        for line in tail.suffix(8) {
            let lower = line.lowercased()
            if lower.contains("waiting for"), lower.contains("timer") {
                return "底部后台任务「timer」"
            }
            if lower.contains("background tasks are running") {
                return "底部后台任务「background tasks」"
            }
        }
        return nil
    }

    private static let opencodeBgRegex = try! NSRegularExpression(
        pattern: #"(?i)↓\s*(\d+)\s+(shells?|agents?|subagents?|tasks?|jobs?)\b"#)

    /// OpenCode 回合结束后，底部状态栏会显示 "↓ 1 shell · 265.3K (27%)  ctrl+p commands"。
    /// 只扫最后 2 行状态栏，避免正文引用误判。
    private static func opencodeBackgroundSignal(_ tail: [String]) -> String? {
        var parts: [String] = []
        for line in tail.suffix(2) {
            let nsRange = NSRange(line.startIndex..., in: line)
            for hit in opencodeBgRegex.matches(in: line, range: nsRange) {
                guard let nRange = Range(hit.range(at: 1), in: line),
                      let kindRange = Range(hit.range(at: 2), in: line),
                      let n = Int(line[nRange]), n > 0 else { continue }
                parts.append("\(n) \(line[kindRange].lowercased())")
            }
        }
        guard !parts.isEmpty else { return nil }
        return "状态栏含后台任务「\(parts.joined(separator: " / "))」"
    }

    private static let ompSubagentsRegex = try! NSRegularExpression(
        pattern: #"(?i)\bSubagents\b[^\d]{0,12}(\d+)\s+running\b"#)

    /// OMP 回合结束后，子代理 HUD 或状态栏的 agent/job 徽标仍显示计数。
    private static func ompBackgroundSignal(_ tail: [String]) -> String? {
        var agents: Int?
        var jobs: Int?
        let statusStart = max(0, tail.count - 2)
        for (idx, line) in tail.suffix(10).enumerated() {
            let lineIndex = max(0, tail.count - 10) + idx
            if agents == nil, let hit = ompSubagentsRegex.firstMatch(
                in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(hit.range(at: 1), in: line), let n = Int(line[range]), n > 0 {
                agents = n
            }
            let inStatus = lineIndex >= statusStart
            if agents == nil {
                agents = badgeCount(in: line, icons: inStatus ? ["👥", "", "AG"] : ["👥", ""])
            }
            if jobs == nil {
                jobs = badgeCount(in: line, icons: inStatus ? ["⚙", "", "bg"] : ["⚙", ""])
            }
        }

        var parts: [String] = []
        if let agents { parts.append("\(agents) agent\(agents == 1 ? "" : "s")") }
        if let jobs { parts.append("\(jobs) job\(jobs == 1 ? "" : "s")") }
        guard !parts.isEmpty else { return nil }
        return "底部后台任务「\(parts.joined(separator: " / "))」"
    }

    private static func badgeCount(in line: String, icons: [String]) -> Int? {
        for icon in icons {
            guard let range = line.range(of: icon) else { continue }
            if range.lowerBound != line.startIndex,
               !line[line.index(before: range.lowerBound)].isWhitespace {
                continue
            }
            var rest = line[range.upperBound...]
            while let first = rest.first, first == " " { rest = rest.dropFirst() }
            let digits = rest.prefix(while: \.isNumber)
            guard !digits.isEmpty else { continue }
            let after = rest.dropFirst(digits.count)
            guard after.isEmpty || after.first?.isWhitespace == true,
                  let count = Int(digits), count > 0 else { continue }
            return count
        }
        return nil
    }

    static func project(from windowName: String) -> String {
        let first = windowName.components(separatedBy: " — ").first ?? windowName
        return first.trimmingCharacters(in: .whitespaces)
    }

    static func cleanTitle(_ title: String, agent: AgentKind) -> String {
        if agent == .agy {
            // Terminal 标签页默认标题是「终端」，agy 在普通 Terminal 里不设置会话标题；
            // 若该标签页之前运行过 omp，可能残留 "π > …" 标题，一并视为空。
            let t = title.trimmingCharacters(in: .whitespaces)
            return (t == "终端" || t == "Terminal" || parseOMPTitle(t) != nil) ? "" : t
        }
        if agent == .omp, let info = parseOMPTitle(title) {
            return info.label
        }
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
        case .waiting: return 0
        case .doneUnseen: return 1
        case .running: return 2
        case .background: return 3
        case .idle: return 4
        case .shell: return 5
        }
    }

    var label: String {
        switch self {
        case .waiting: return "等你处理"
        case .running: return "运行中"
        case .background: return "后台运行"
        case .doneUnseen: return "完成未看"
        case .idle: return "空闲"
        case .shell: return "普通终端"
        }
    }
}

extension AgentState {
    /// 运行中或后台运行，都算“进行中”
    var isActive: Bool { self == .running || self == .background }
}
