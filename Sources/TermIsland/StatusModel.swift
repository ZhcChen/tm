import AppKit
import Combine

enum AgentKind: String, CaseIterable {
    case claude = "Claude"
    case codex = "Codex"
    case opencode = "OpenCode"
    case none = ""
}

enum AgentState: Equatable, CaseIterable {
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
    var reason: String      // 判定依据（诊断用）
    var processes: [String]
}

/// 一次“运行 → 完成”事件。
struct CompletionRecord: Identifiable, Equatable {
    let id = UUID()
    let tty: String
    let windowID: Int
    let tabIndex: Int
    let project: String
    let title: String
    let agent: AgentKind
    let startedAt: Date
    let finishedAt: Date
    var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }
}

@MainActor
final class StatusModel: ObservableObject {
    @Published private(set) var items: [TermItem] = []
    @Published private(set) var history: [CompletionRecord] = []   // 仅内存，最新在前
    @Published private(set) var lastError: String?
    @Published private(set) var lastPollAt: Date?
    @Published private(set) var lastPollDuration: TimeInterval = 0
    /// 最近一次完成事件，用于灵动岛短暂展开提示。
    @Published private(set) var flash: TermItem?

    let settings = AppSettings.shared
    private var timer: Timer?
    private var polling = false
    private var firstPoll = true
    /// 连续判定为“非运行”的次数，用于防抖（工具调用间隙标题会短暂变化）。
    private var idleStreak: [String: Int] = [:]
    private var flashTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    static let historyLimit = 500

    var visibleItems: [TermItem] {
        let list = settings.showShells ? items : items.filter { $0.agent != .none }
        return list.sorted { a, b in
            if a.state.rank != b.state.rank { return a.state.rank < b.state.rank }
            return a.since > b.since
        }
    }
    var runningCount: Int { items.filter { $0.state == .running }.count }
    var doneCount: Int { items.filter { $0.state == .doneUnseen }.count }
    var agentCount: Int { items.filter { $0.agent != .none }.count }

    func start() {
        // 设置变化需要刷新界面（是否显示普通终端）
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
        TerminalProbe.focus(windowID: item.windowID, tabIndex: item.tabIndex)
    }

    func open(_ record: CompletionRecord) {
        if let item = items.first(where: { $0.id == record.tty }) {
            open(item)
        } else {
            TerminalProbe.focus(windowID: record.windowID, tabIndex: record.tabIndex)
        }
    }

    func markAllSeen() {
        for i in items.indices where items[i].state == .doneUnseen {
            items[i].state = .idle
        }
    }

    func clearHistory() { history.removeAll() }

    func refreshNow() { poll() }

    private func markSeen(_ id: String) {
        if let i = items.firstIndex(where: { $0.id == id }), items[i].state == .doneUnseen {
            items[i].state = .idle
        }
    }

    private func poll() {
        guard !polling else { return }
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
            }
        }
    }

    private func apply(_ snaps: [TabSnapshot]) {
        let now = Date()
        let terminalFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Terminal"
        let old = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var next: [TermItem] = []
        var completed: [TermItem] = []

        var seen = Set<String>()
        for s in snaps {
            // Terminal 偶尔会把同一标签页报两次，按 tty 去重
            guard seen.insert(s.tty).inserted else { continue }
            let agent = Self.detectAgent(s.procs)
            let verdict = agent == .none ? (false, "无 agent 进程") : Self.judge(agent: agent, title: s.title, tail: s.tail)
            let isFront = terminalFront && s.widx == 1 && s.selected && !s.mini
            let prev = old[s.tty]

            var state: AgentState
            if agent == .none {
                state = .shell
                idleStreak[s.tty] = nil
            } else if verdict.0 {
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
                agent: agent, state: state, since: since, isFront: isFront,
                reason: verdict.1, processes: s.procs)

            // 运行 → 完成（无论是否正在看着该终端，都记入历史）
            if !firstPoll, let prev, prev.state == .running, state == .doneUnseen || state == .idle {
                history.insert(CompletionRecord(
                    tty: item.id, windowID: item.windowID, tabIndex: item.tabIndex,
                    project: item.project, title: item.title, agent: item.agent,
                    startedAt: prev.since, finishedAt: now), at: 0)
                if state == .doneUnseen { completed.append(item) }
            }
            next.append(item)
        }

        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        let alive = Set(next.map(\.id))
        idleStreak = idleStreak.filter { alive.contains($0.key) }
        items = next
        firstPoll = false

        if let c = completed.first {
            if settings.playSound { NSSound(named: NSSound.Name(settings.soundName))?.play() }
            if settings.flashOnComplete { showFlash(c) }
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

    static func isRunning(agent: AgentKind, title: String, tail: [String]) -> Bool {
        judge(agent: agent, title: title, tail: tail).0
    }

    /// 运行中判定，返回（是否运行, 依据）：
    /// - 三种 agent 运行时，底部提示区都会出现 "esc to interrupt" / "esc interrupt"。
    /// - Claude Code 另外会在标题前放转圈字符（◐◓◑◒ 或盲文点阵），空闲时是 ✳。
    static func judge(agent: AgentKind, title: String, tail: [String]) -> (Bool, String) {
        let footer = tail.suffix(8).joined(separator: "\n").lowercased()
        if footer.contains("esc to interrupt") { return (true, "底部 8 行含「esc to interrupt」") }
        if footer.contains("esc interrupt") { return (true, "底部 8 行含「esc interrupt」") }
        if agent == .claude, let first = title.unicodeScalars.first {
            if spinnerScalars.contains(first) || ((0x2801...0x28FF).contains(first.value)) {
                return (true, "标题前缀为转圈字符「\(first)」")
            }
            if first == "✳" { return (false, "标题前缀为「✳」（空闲）") }
        }
        return (false, "无运行信号")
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

    var label: String {
        switch self {
        case .running: return "运行中"
        case .doneUnseen: return "完成未看"
        case .idle: return "空闲"
        case .shell: return "普通终端"
        }
    }
}
