import AppKit
import SwiftUI

// MARK: - 窗口：圆角、无边框、系统阴影

/// 无标题栏的卡片窗口。borderless 默认不能成为 key，这里放开以便输入搜索。
final class CardWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// borderless 没有关闭按钮，⌘W 的 performClose 会直接蜂鸣，改为直接关闭。
    override func performClose(_ sender: Any?) { close() }
    override func performMiniaturize(_ sender: Any?) { miniaturize(sender) }
}

/// 管理主界面窗口。打开时临时切为普通应用（出现在 Dock / ⌘Tab），关闭后回到仅灵动岛。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let cornerRadius: CGFloat = 18

    private var window: CardWindow?
    private let model: StatusModel
    private var zoomRestoreFrame: NSRect?

    init(model: StatusModel) { self.model = model }

    /// 调试用：在其他窗口后方打开指定页面，不抢前台（供截图验证）。
    func showInBackground(section: MainSection) {
        show(section: section, activate: false)
        if ProcessInfo.processInfo.environment["TI_DEBUG_TALL"] == "1", let w = window {
            w.setFrame(NSRect(x: w.frame.minX, y: 60, width: w.frame.width, height: 1040), display: true)
        }
        window?.orderBack(nil)
    }

    var windowNumber: Int? { window?.windowNumber }

    func show(section: MainSection = .sessions, activate: Bool = true) {
        if window == nil {
            let w = CardWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 640),
                               styleMask: [.borderless, .resizable, .miniaturizable],
                               backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 780, height: 440)
            w.delegate = self
            w.title = "NotchDeck"

            // 背景：侧边栏毛玻璃，按圆角遮罩
            let effect = NSVisualEffectView()
            effect.material = .sidebar
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.maskImage = Self.roundedMask(radius: Self.cornerRadius)
            let host = NSHostingView(rootView: MainView(
                model: model, settings: AppSettings.shared, initial: section,
                actions: WindowActions(
                    close: { [weak self] in self?.window?.close() },
                    minimize: { [weak self] in self?.window?.miniaturize(nil) },
                    zoom: { [weak self] in self?.toggleZoom() })))
            host.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(host)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                host.topAnchor.constraint(equalTo: effect.topAnchor),
                host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
            w.contentView = effect
            w.center()
            w.setFrameAutosaveName("TermIslandMainCard")
            window = w
        }
        window?.invalidateShadow()
        guard activate else { return }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [weak self] in self?.window?.invalidateShadow() }
    }

    private func toggleZoom() {
        guard let w = window, let screen = w.screen ?? NSScreen.main else { return }
        if let restore = zoomRestoreFrame {
            w.setFrame(restore, display: true, animate: true)
            zoomRestoreFrame = nil
        } else {
            zoomRestoreFrame = w.frame
            w.setFrame(screen.visibleFrame.insetBy(dx: 8, dy: 8), display: true, animate: true)
        }
        w.invalidateShadow()
    }

    func windowDidResize(_ notification: Notification) { window?.invalidateShadow() }

    func windowWillClose(_ notification: Notification) {
        if !ScreenshotEditorController.shared.isVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.set()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        img.resizingMode = .stretch
        return img
    }
}

struct WindowActions {
    var close: () -> Void
    var minimize: () -> Void
    var zoom: () -> Void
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

// MARK: - 根视图

struct MainView: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var settings: AppSettings
    @State private var section: MainSection
    let actions: WindowActions

    init(model: StatusModel, settings: AppSettings, initial: MainSection, actions: WindowActions) {
        self.model = model
        self.settings = settings
        self.actions = actions
        _section = State(initialValue: initial)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 210)
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                switch section {
                case .sessions: SessionsView(model: model)
                case .history: HistoryView(model: model)
                case .settings: SettingsView(settings: settings)
                case .diagnostics: DiagnosticsView(model: model)
                }
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12,
                                              style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 2, x: -1, y: 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: MainWindowController.cornerRadius, style: .continuous))
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            TrafficLights(actions: actions)
                .padding(.leading, 18)
                .padding(.top, 18)

            HStack(spacing: 8) {
                Image(systemName: "capsule.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Text("NotchDeck").font(.system(size: 15, weight: .semibold))
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("v\(version)")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 14)

            VStack(spacing: 2) {
                ForEach(MainSection.allCases) { s in
                    SidebarItem(section: s, selected: section == s, badge: badge(for: s)) {
                        section = s
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            VStack(alignment: .leading, spacing: 6) {
                summaryRow(color: .pink, label: "等你处理", value: model.waitingCount)
                summaryRow(color: .orange, label: "运行中", value: model.runningCount)
                summaryRow(color: AgentState.backgroundTint, label: "后台运行", value: model.backgroundCount)
                summaryRow(color: .green, label: "未看", value: model.unseenDoneCount)
                summaryRow(color: .secondary, label: "agent 终端", value: model.agentCount)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05)))
            .padding(12)
        }
    }

    private func summaryRow(color: Color, label: String, value: Int) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Text("\(value)").font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
        }
    }

    private func badge(for s: MainSection) -> SidebarBadge? {
        switch s {
        case .sessions where model.waitingCount > 0: return .count(model.waitingCount, .pink)
        case .sessions where model.runningCount > 0: return .count(model.runningCount, .orange)
        case .history where !model.history.isEmpty: return .count(model.history.count, .secondary)
        case .diagnostics where model.lastError != nil: return .warning
        default: return nil
        }
    }
}

enum SidebarBadge {
    case count(Int, Color)
    case warning
}

struct SidebarItem: View {
    let section: MainSection
    let selected: Bool
    let badge: SidebarBadge?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                Text(section.rawValue).font(.system(size: 13, weight: selected ? .semibold : .regular))
                Spacer()
                switch badge {
                case .count(let n, let c):
                    Text("\(n)").font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit().foregroundStyle(c)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(c.opacity(0.12)))
                case .warning:
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                case nil:
                    EmptyView()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.primary.opacity(0.09) : (hover ? Color.primary.opacity(0.05) : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// 自绘的关闭 / 最小化 / 缩放按钮，悬停时显示符号。
struct TrafficLights: View {
    let actions: WindowActions
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            light(Color(red: 1.0, green: 0.37, blue: 0.34), "xmark", actions.close)
            light(Color(red: 1.0, green: 0.74, blue: 0.18), "minus", actions.minimize)
            light(Color(red: 0.16, green: 0.78, blue: 0.25), "plus", actions.zoom)
        }
        .onHover { hover = $0 }
    }

    private func light(_ color: Color, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle().fill(color)
                .frame(width: 12, height: 12)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                .overlay(
                    Image(systemName: symbol)
                        .font(.system(size: 7, weight: .heavy))
                        .foregroundStyle(Color.black.opacity(0.55))
                        .opacity(hover ? 1 : 0))
        }
        .buttonStyle(.plain)
    }
}

/// 每页顶部的标题栏：标题、副标题、右侧操作区。
struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 20, weight: .bold))
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 14)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(width: 240, height: 30)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

/// 内容卡片：圆角 + 轻阴影，用来承载表格。
struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2))
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
    }
}

// MARK: - 会话总览

enum StateFilter: String, CaseIterable, Identifiable {
    case all = "全部", waiting = "等你处理", running = "运行中", background = "后台运行", done = "完成未看", idle = "空闲", shell = "普通终端"
    var id: String { rawValue }
    func match(_ s: AgentState) -> Bool {
        switch self {
        case .all: return true
        case .waiting: return s == .waiting
        case .running: return s == .running
        case .background: return s == .background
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
        let base = filter == .all ? model.visibleItems : model.items
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return base
            .filter { filter.match($0.state) }
            .filter { q.isEmpty || "\($0.project) \($0.title) \($0.agent.searchTerms) \($0.id)".lowercased().contains(q) }
            .sorted(by: StatusModel.order)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "会话总览", subtitle: "双击一行打开对应终端") {
                SearchField(text: $query, prompt: "搜索目录、标题、agent、tty")
            }

            HStack(spacing: 12) {
                Picker("", selection: $filter) {
                    ForEach(StateFilter.allCases) { f in Text(f.rawValue).tag(f) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 560)
                Spacer()
                Button("全部标为已看") { model.markAllSeen() }
                    .disabled(model.unseenDoneCount == 0)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 14)

            Card {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Table(rows, selection: $selection) {
                        TableColumn("状态") { item in
                            HStack(spacing: 6) {
                                StateIcon(state: item.state).frame(width: 13, height: 13)
                                Text(item.displayLabel).foregroundStyle(item.state.color)
                                if item.state == .background, let d = item.bgDetail {
                                    Text(d).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .width(min: 110, ideal: 150, max: 200)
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
                    .scrollContentBackground(.hidden)
                    .contextMenu(forSelectionType: TermItem.ID.self) { ids in
                        if let id = ids.first, let item = model.items.first(where: { $0.id == id }) {
                            Button("打开终端") { model.open(item) }
                            Button("用 \(EditorLauncher.currentName) 打开目录") { EditorLauncher.open(item) }
                            Button("在 Finder 中显示") { EditorLauncher.revealInFinder(item) }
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
        }
    }
}

// MARK: - 完成记录

struct HistoryView: View {
    @ObservedObject var model: StatusModel
    @State private var selection = Set<CompletionRecord.ID>()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "完成记录",
                       subtitle: "仅本次运行期间 · 最多 \(StatusModel.historyLimit) 条 · 双击打开终端") {
                Button("清空记录") { model.clearHistory() }.disabled(model.history.isEmpty)
            }
            Card {
                Table(model.history, selection: $selection) {
                    TableColumn("全部结束") { r in
                        Text(r.finishedAt.formatted(date: .omitted, time: .standard)).monospacedDigit()
                    }
                    .width(min: 70, ideal: 78, max: 100)
                    TableColumn("目录") { r in Text(r.project).fontWeight(.medium) }
                        .width(min: 80, ideal: 100)
                    TableColumn("Agent") { r in Text(r.agent.rawValue) }
                        .width(min: 55, ideal: 70, max: 90)
                    TableColumn("会话标题") { r in
                        Text(r.title.isEmpty || r.title == r.project ? "—" : r.title).foregroundStyle(.secondary)
                    }
                    .width(min: 100, ideal: 150)
                    TableColumn("回合结束") { r in
                        Text(r.turnEndedAt.map { $0.formatted(date: .omitted, time: .standard) } ?? "—")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .width(min: 70, ideal: 80, max: 100)
                    TableColumn("前台时长") { r in Text(formatDuration(r.foregroundDuration)).monospacedDigit() }
                        .width(min: 60, ideal: 75, max: 100)
                    TableColumn("后台时长") { r in
                        Text(r.backgroundDuration.map(formatDuration) ?? "—").monospacedDigit()
                            .foregroundStyle(r.backgroundDuration == nil ? Color.secondary : AgentState.backgroundTint)
                    }
                    .width(min: 60, ideal: 75, max: 100)
                }
                .scrollContentBackground(.hidden)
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
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 28)).foregroundStyle(.tertiary)
                            Text("还没有完成记录").foregroundStyle(.secondary)
                            Text("agent 从运行变为空闲时会记在这里；仅保存在内存，退出应用即清空。")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 设置

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject private var screenshot = ScreenshotManager.shared
    @State private var translateTestState: TranslationServiceState?
    @State private var translateTestLatencyMs: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "设置", subtitle: "修改即时生效，并在重启后保留")
            Form {
                Section("状态检测") {
                    Picker("刷新间隔", selection: $settings.pollInterval) {
                        ForEach(AppSettings.pollOptions, id: \.self) { v in
                            Text(v == 1.5 ? "1.5 秒（默认）" : "\(v.formatted()) 秒").tag(v)
                        }
                    }
                    Toggle("显示没有 agent 的普通终端", isOn: $settings.showShells)
                    Picker("同一状态内排序", selection: $settings.sortMode) {
                        ForEach(SortMode.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section("完成提醒") {
                    Toggle("灵动岛弹出完成提示", isOn: $settings.flashOnComplete)
                Toggle("回合结束（后台仍在跑）时提醒", isOn: $settings.notifyTurnEnd)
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
                    Toggle("刘海左侧显示后台运行数", isOn: $settings.showBackgroundCount)
                    Picker("展开后的最大高度", selection: $settings.islandMaxFraction) {
                        ForEach(AppSettings.islandHeightOptions, id: \.0) { Text($0.1).tag($0.0) }
                    }
                }
                Section("打开目录") {
                Picker("默认编辑器", selection: $settings.editorBundleID) {
                    ForEach(EditorLauncher.available(including: settings.editorBundleID)) { e in
                        Text(e.name).tag(e.bundleID)
                    }
                }
                HStack {
                    Text("其他应用").foregroundStyle(.secondary)
                    Spacer()
                    Button("选择应用…") { EditorLauncher.chooseCustomApp() }
                }
                Text("灵动岛里悬停某一行时点 📁 按钮，或右键选择「打开目录」；目录取自该终端里 agent 进程（无则 shell）的工作目录。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("截图") {
                Toggle("启用全局截图快捷键", isOn: $settings.screenshotEnabled)
                HStack {
                    Text("快捷键")
                    Spacer()
                    ShortcutRecorderButton(shortcut: $settings.screenshotShortcut)
                        .disabled(!settings.screenshotEnabled)
                    Button("恢复默认") {
                        settings.screenshotShortcut = .defaultScreenshot
                    }
                    .disabled(settings.screenshotShortcut == .defaultScreenshot)
                }
                if let err = screenshot.registerError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
                if let err = screenshot.lastCaptureError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
                Toggle("截图后打开标注编辑器", isOn: $settings.screenshotEditAfterCapture)
                Toggle("播放快门声", isOn: $settings.screenshotPlaySound)
                Toggle("同时保存到文件夹", isOn: $settings.screenshotSaveToFile)
                if settings.screenshotSaveToFile {
                    HStack {
                        Text(settings.screenshotSaveFolder)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("选择目录…") { ScreenshotManager.chooseSaveFolder() }
                    }
                }
                HStack {
                    Button("立即截图") { screenshot.capture() }
                    Button("打开「屏幕录制」设置") {
                        NSWorkspace.shared.open(URL(string:
                            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }
                }
                Text("拖拽框选区域、轻点一下直接截全屏、右键或 Esc 取消；截完支持矩形/圆圈/箭头/画笔/文字/马赛克标注，按回车完成并复制到剪贴板。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("截图翻译（OCR + 模型服务）") {
                Picker("识别引擎", selection: $settings.translateEngine) {
                    ForEach(TranslationEngineMode.allCases) { Text($0.label).tag($0) }
                }
                Picker("目标语言", selection: $settings.translateTarget) {
                    ForEach(TranslationTarget.allCases) { Text($0.label).tag($0) }
                }
                TextField("服务地址", text: $settings.translateBaseURL)
                TextField("模型名称", text: $settings.translateModel)
                TextField("钥匙串服务名", text: $settings.translateKeychainService)
                SecureField("自定义 API Key（留空读钥匙串）", text: $settings.translateAPIKey)
                HStack(spacing: 10) {
                    Button("测试连接") {
                        let config = settings.translationConfig
                        translateTestState = .checking
                        translateTestLatencyMs = nil
                        Task {
                            let t0 = Date()
                            let state = await TranslationClient.checkAvailability(config: config)
                            let ms = Int(Date().timeIntervalSince(t0) * 1000)
                            await MainActor.run {
                                translateTestState = state
                                translateTestLatencyMs = ms
                            }
                        }
                    }
                    switch translateTestState {
                    case .checking:
                        ProgressView().controlSize(.small)
                        Text("检测中…").font(.caption).foregroundStyle(.secondary)
                    case .available(let model):
                        Text("在线 · \(model)\(translateTestLatencyMs.map { " (\($0)ms)" } ?? "")")
                            .font(.caption).foregroundStyle(.green)
                    case .unavailable(let reason):
                        Text(reason).font(.caption).foregroundStyle(.red).lineLimit(1)
                    case nil:
                        EmptyView()
                    }
                }
                Text("打开截图编辑器时后台预热 OCR，点「翻译」（或按 T）先本地过滤已有目标语言/代码与去重，再单次 SSE 流式逐行覆盖译文；OCR 空检出时自动回退 1 次 AI 视觉识别。")
                    .font(.caption).foregroundStyle(.secondary)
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
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 4)
        }
        .onAppear { settings.refreshLaunchAtLogin() }
    }
}

// MARK: - 诊断

struct DiagnosticsView: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "诊断", subtitle: "读取「终端」的状态与每个终端的判定依据") {
                if model.lastError.map(isPermission) == true {
                    Button("打开「自动化」设置") {
                        NSWorkspace.shared.open(URL(string:
                            "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                }
                Button("立即刷新") { model.refreshNow() }
            }

            HStack(spacing: 12) {
                StatTile(title: "权限") {
                    if let err = model.lastError {
                        Label(isPermission(err) ? "未授权" : "读取失败", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                    } else if model.lastPollAt != nil {
                        Label("已授权", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Text("尚未读取").foregroundStyle(.secondary)
                    }
                }
                StatTile(title: "最近读取") {
                    Text(model.lastPollAt.map { $0.formatted(date: .omitted, time: .standard) } ?? "—")
                }
                StatTile(title: "读取耗时") {
                    Text(String(format: "%.0f ms", model.lastPollDuration * 1000))
                }
                StatTile(title: "监听进程") {
                    Text("\(model.watchedProcessCount) 个")
                }
                StatTile(title: "最近错误") {
                    Text(model.lastError ?? "无")
                        .foregroundStyle(model.lastError == nil ? Color.secondary : Color.red)
                        .lineLimit(1).truncationMode(.middle)
                        .help(model.lastError ?? "")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)

            Text("判定依据").font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 24).padding(.bottom, 8)

            Card {
                Table(model.items.sorted { $0.state.rank < $1.state.rank }) {
                    TableColumn("目录") { i in Text(i.project) }.width(min: 80, ideal: 110)
                    TableColumn("TTY") { i in
                        Text(i.id.replacingOccurrences(of: "/dev/", with: ""))
                            .font(.system(.body, design: .monospaced))
                    }
                    .width(min: 70, ideal: 80, max: 100)
                    TableColumn("状态") { i in Text(i.displayLabel).foregroundStyle(i.state.color) }
                        .width(min: 70, ideal: 80, max: 100)
                    TableColumn("依据") { i in Text(i.reason) }.width(min: 160, ideal: 240)
                    TableColumn("进程") { i in
                        Text(i.processes.joined(separator: " › ")).foregroundStyle(.secondary)
                    }
                    .width(min: 160, ideal: 260)
                }
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func isPermission(_ m: String) -> Bool {
        m.contains("-1743") || m.contains("Not authorized") || m.contains("不允许")
    }
}

struct StatTile<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            content()
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2))
    }
}

extension AgentState {
    var color: Color {
        switch self {
        case .waiting: return .pink
        case .running: return .orange
        case .background: return AgentState.backgroundTint
        case .doneUnseen: return .green
        default: return .secondary
        }
    }
}
