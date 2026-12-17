import AppKit
import SwiftUI

/// 管理主界面窗口。打开时临时切为普通应用（出现在 Dock / ⌘Tab），关闭后回到仅灵动岛。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: StatusModel

    init(model: StatusModel) { self.model = model }

    /// 调试用：在其他窗口后方打开指定页面，不抢前台（供截图验证）。
    func showInBackground(section: MainSection) {
        show(section: section, activate: false)
        window?.orderBack(nil)
    }

    var windowNumber: Int? { window?.windowNumber }

    func show(section: MainSection = .sessions, activate: Bool = true) {
        if window == nil {
            let host = NSHostingController(rootView: MainView(model: model, settings: AppSettings.shared,
                                                             initial: section))
            let w = NSWindow(contentViewController: host)
            w.title = "TermIsland"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 980, height: 620))
            w.minSize = NSSize(width: 760, height: 420)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("TermIslandMain")
            window = w
        }
        guard activate else { return }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

enum MainSection: String, CaseIterable, Identifiable {
    case sessions = "会话总览"
    case history = "完成记录"
    case settings = "设置"
    case diagnostics = "诊断"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .sessions: return "rectangle.stack"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        case .diagnostics: return "stethoscope"
        }
    }
}

struct MainView: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var settings: AppSettings
    @State var section: MainSection?

    init(model: StatusModel, settings: AppSettings, initial: MainSection) {
        self.model = model
        self.settings = settings
        _section = State(initialValue: initial)
    }

    var body: some View {
        NavigationSplitView {
            List(MainSection.allCases, selection: $section) { s in
                Label {
                    HStack {
                        Text(s.rawValue)
                        Spacer()
                        badge(for: s)
                    }
                } icon: { Image(systemName: s.icon) }
                .tag(s)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            switch section ?? .sessions {
            case .sessions: SessionsView(model: model)
            case .history: HistoryView(model: model)
            case .settings: SettingsView(settings: settings)
            case .diagnostics: DiagnosticsView(model: model)
            }
        }
    }

    @ViewBuilder private func badge(for s: MainSection) -> some View {
        switch s {
        case .sessions where model.runningCount > 0:
            Text("\(model.runningCount)").font(.caption.monospacedDigit()).foregroundStyle(.orange)
        case .history where !model.history.isEmpty:
            Text("\(model.history.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        case .diagnostics where model.lastError != nil:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        default:
            EmptyView()
        }
    }
}

// MARK: - 会话总览

enum StateFilter: String, CaseIterable, Identifiable {
    case all = "全部", running = "运行中", done = "完成未看", idle = "空闲", shell = "普通终端"
    var id: String { rawValue }
    func match(_ s: AgentState) -> Bool {
        switch self {
        case .all: return true
        case .running: return s == .running
        case .done: return s == .doneUnseen
        case .idle: return s == .idle
        case .shell: return s == .shell
        }
    }
}

struct SessionsView: View {
    @ObservedObject var model: StatusModel
    @State private var filter: StateFilter = .all
    @State private var query = ""
    @State private var selection = Set<TermItem.ID>()

    private var rows: [TermItem] {
        let base = filter == .shell ? model.items : (filter == .all ? model.visibleItems : model.items)
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return base
            .filter { filter.match($0.state) }
            .filter { q.isEmpty || "\($0.project) \($0.title) \($0.agent.rawValue) \($0.id)".lowercased().contains(q) }
            .sorted { a, b in a.state.rank != b.state.rank ? a.state.rank < b.state.rank : a.since > b.since }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("", selection: $filter) {
                    ForEach(StateFilter.allCases) { f in Text(f.rawValue).tag(f) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)
                Spacer()
                Text("运行中 \(model.runningCount) · 完成未看 \(model.doneCount) · agent \(model.agentCount)")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Button("全部标为已看") { model.markAllSeen() }
                    .disabled(model.doneCount == 0)
            }
            .padding(12)

            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Table(rows, selection: $selection) {
                    TableColumn("状态") { item in
                        HStack(spacing: 6) {
                            StateIcon(state: item.state).frame(width: 13, height: 13)
                            Text(item.state.label).foregroundStyle(item.state.color)
                        }
                    }
                    .width(min: 90, ideal: 100, max: 120)
                    TableColumn("目录") { item in Text(item.project).fontWeight(.medium) }
                        .width(min: 90, ideal: 120)
                    TableColumn("Agent") { item in Text(item.agent == .none ? "—" : item.agent.rawValue) }
                        .width(min: 60, ideal: 80, max: 100)
                    TableColumn("会话标题") { item in
                        Text(item.title.isEmpty || item.title == item.project ? "—" : item.title)
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 140, ideal: 240)
                    TableColumn("TTY") { item in
                        Text(item.id.replacingOccurrences(of: "/dev/", with: ""))
                            .font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                    }
                    .width(min: 70, ideal: 80, max: 100)
                    TableColumn("持续") { item in
                        Text(formatDuration(ctx.date.timeIntervalSince(item.since))).monospacedDigit()
                    }
                    .width(min: 60, ideal: 80, max: 100)
                }
                .contextMenu(forSelectionType: TermItem.ID.self) { ids in
                    if let id = ids.first, let item = model.items.first(where: { $0.id == id }) {
                        Button("打开终端") { model.open(item) }
                    }
                } primaryAction: { ids in
                    if let id = ids.first, let item = model.items.first(where: { $0.id == id }) {
                        model.open(item)
                    }
                }
            }
            .overlay {
                if rows.isEmpty {
                    Text(query.isEmpty ? "没有符合条件的终端" : "没有匹配「\(query)」的终端")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .searchable(text: $query, prompt: "搜索目录、标题、agent、tty")
        .navigationTitle("会话总览")
        .navigationSubtitle("双击打开对应终端")
    }
}

// MARK: - 完成记录

struct HistoryView: View {
    @ObservedObject var model: StatusModel
    @State private var selection = Set<CompletionRecord.ID>()

    var body: some View {
        Table(model.history, selection: $selection) {
            TableColumn("完成时间") { r in
                Text(r.finishedAt.formatted(date: .omitted, time: .standard)).monospacedDigit()
            }
            .width(min: 80, ideal: 90, max: 110)
            TableColumn("目录") { r in Text(r.project).fontWeight(.medium) }
                .width(min: 90, ideal: 130)
            TableColumn("Agent") { r in Text(r.agent.rawValue) }
                .width(min: 60, ideal: 80, max: 100)
            TableColumn("会话标题") { r in
                Text(r.title.isEmpty || r.title == r.project ? "—" : r.title).foregroundStyle(.secondary)
            }
            .width(min: 140, ideal: 240)
            TableColumn("运行时长") { r in Text(formatDuration(r.duration)).monospacedDigit() }
                .width(min: 70, ideal: 90, max: 110)
        }
        .contextMenu(forSelectionType: CompletionRecord.ID.self) { ids in
            if let id = ids.first, let r = model.history.first(where: { $0.id == id }) {
                Button("打开终端") { model.open(r) }
            }
        } primaryAction: { ids in
            if let id = ids.first, let r = model.history.first(where: { $0.id == id }) { model.open(r) }
        }
        .overlay {
            if model.history.isEmpty {
                VStack(spacing: 6) {
                    Text("还没有完成记录").foregroundStyle(.secondary)
                    Text("agent 从运行变为空闲时会记在这里；仅保存在内存，退出应用即清空。")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .toolbar {
            Button("清空记录") { model.clearHistory() }.disabled(model.history.isEmpty)
        }
        .navigationTitle("完成记录")
        .navigationSubtitle("仅本次运行期间 · 最多 \(StatusModel.historyLimit) 条")
    }
}

// MARK: - 设置

struct SettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section("状态检测") {
                Picker("刷新间隔", selection: $settings.pollInterval) {
                    ForEach(AppSettings.pollOptions, id: \.self) { v in
                        Text(v == 1.5 ? "1.5 秒（默认）" : "\(v.formatted()) 秒").tag(v)
                    }
                }
                Toggle("显示没有 agent 的普通终端", isOn: $settings.showShells)
            }
            Section("完成提醒") {
                Toggle("灵动岛弹出完成提示", isOn: $settings.flashOnComplete)
                Toggle("播放提示音", isOn: $settings.playSound)
                HStack {
                    Picker("提示音", selection: $settings.soundName) {
                        ForEach(AppSettings.systemSounds, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(!settings.playSound)
                    Button("试听") { settings.previewSound() }
                }
            }
            Section("灵动岛") {
                Picker("鼠标移开后收起", selection: $settings.collapseDelay) {
                    ForEach(AppSettings.collapseOptions, id: \.0) { Text($0.1).tag($0.0) }
                }
            }
            Section("启动") {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }))
                if let err = settings.launchAtLoginError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .onAppear { settings.refreshLaunchAtLogin() }
    }
}

// MARK: - 诊断

struct DiagnosticsView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("读取「终端」") {
                    LabeledContent("权限") {
                        if let err = model.lastError {
                            Label(isPermission(err) ? "未授权" : "读取失败", systemImage: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                        } else if model.lastPollAt != nil {
                            Label("已授权", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                        } else {
                            Text("尚未读取").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("最近读取") {
                        Text(model.lastPollAt.map { $0.formatted(date: .omitted, time: .standard) } ?? "—")
                            .monospacedDigit()
                    }
                    LabeledContent("读取耗时") {
                        Text(String(format: "%.0f ms", model.lastPollDuration * 1000)).monospacedDigit()
                    }
                    LabeledContent("最近错误") {
                        Text(model.lastError ?? "无").foregroundStyle(model.lastError == nil ? Color.secondary : Color.red)
                            .textSelection(.enabled)
                    }
                    HStack {
                        Button("立即刷新") { model.refreshNow() }
                        if model.lastError.map(isPermission) == true {
                            Button("打开「自动化」设置") {
                                NSWorkspace.shared.open(URL(string:
                                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 270)

            Text("判定依据").font(.headline).padding(.horizontal, 20).padding(.top, 4)
            Table(model.items.sorted { $0.state.rank < $1.state.rank }) {
                TableColumn("目录") { i in Text(i.project) }.width(min: 80, ideal: 110)
                TableColumn("TTY") { i in
                    Text(i.id.replacingOccurrences(of: "/dev/", with: ""))
                        .font(.system(.body, design: .monospaced))
                }
                .width(min: 70, ideal: 80, max: 100)
                TableColumn("状态") { i in Text(i.state.label).foregroundStyle(i.state.color) }
                    .width(min: 70, ideal: 80, max: 100)
                TableColumn("依据") { i in Text(i.reason) }.width(min: 160, ideal: 240)
                TableColumn("进程") { i in
                    Text(i.processes.joined(separator: " › ")).foregroundStyle(.secondary)
                }
                .width(min: 160, ideal: 280)
            }
            .padding([.horizontal, .bottom], 12)
        }
        .navigationTitle("诊断")
    }

    private func isPermission(_ m: String) -> Bool {
        m.contains("-1743") || m.contains("Not authorized") || m.contains("不允许")
    }
}

extension AgentState {
    var color: Color {
        switch self {
        case .running: return .orange
        case .doneUnseen: return .green
        default: return .secondary
        }
    }
}
