import SwiftUI

struct IslandView: View {
    @ObservedObject var model: StatusModel
    @ObservedObject var ui: IslandUI
    @ObservedObject var settings = AppSettings.shared
    let controller: IslandController

    var body: some View {
        let size = ui.size(model: model)
        let radius: CGFloat = ui.expanded ? 22 : (model.flash != nil ? 18 : 10)
        VStack(spacing: 0) {
            header
                .frame(height: ui.metrics.notchHeight)
            if ui.expanded {
                list
                    .transition(.opacity)
                footer
                    .frame(height: IslandUI.footerHeight)
                    .transition(.opacity)
            } else if let f = model.flash {
                FlashRow(event: f)
                    .transition(.opacity)
                    .onTapGesture { controller.open(f.item) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(
            UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
                .fill(Color.black)
        )
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
        .animation(ui.expanded ? IslandUI.expandAnimation : IslandUI.collapseAnimation, value: size)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.flash?.id)
        .contextMenu { menu }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    // MARK: 顶部：刘海两侧的指示

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if model.lastError != nil {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                } else {
                    if model.runningCount > 0 {
                        Spinner(color: .orange).frame(width: 13, height: 13)
                        Text("\(model.runningCount)").foregroundStyle(.orange)
                    }
                    if model.backgroundCount > 0 && settings.showBackgroundCount {
                        Spinner(color: AgentState.backgroundTint, period: 2.2).frame(width: 11, height: 11)
                        Text("\(model.backgroundCount)").foregroundStyle(AgentState.backgroundTint)
                    }
                }
            }
            .frame(width: IslandUI.side(model) - 10, alignment: .leading)
            .padding(.leading, 14)

            Spacer(minLength: ui.metrics.notchWidth - 20)

            HStack(spacing: 5) {
                if model.waitingCount > 0 {
                    Image(systemName: "flag.fill").foregroundStyle(.pink)
                    Text("\(model.waitingCount)").foregroundStyle(.pink)
                }
                if model.doneCount > 0 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("\(model.unseenDoneCount)").foregroundStyle(.green)
                } else if model.turnEndUnseenCount > 0 {
                    Image(systemName: "bell.fill").foregroundStyle(AgentState.backgroundTint)
                    Text("\(model.turnEndUnseenCount)").foregroundStyle(AgentState.backgroundTint)
                } else if model.waitingCount == 0 && model.agentCount > 0 {
                    Image(systemName: "terminal").foregroundStyle(.secondary)
                    Text("\(model.agentCount)").foregroundStyle(.secondary)
                }
            }
            .frame(width: IslandUI.side(model) - 10, alignment: .trailing)
            .padding(.trailing, 14)
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
    }

    // MARK: 展开列表

    private var list: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                if let err = model.lastError {
                    ErrorRow(message: err).frame(height: IslandUI.rowHeight)
                }
                if model.visibleItems.isEmpty && model.lastError == nil {
                    Text("没有检测到运行 agent 的终端")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: IslandUI.rowHeight)
                }
                if settings.islandGrid {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: IslandUI.gridGap),
                                             count: IslandUI.gridColumns),
                              spacing: IslandUI.gridGap) {
                        ForEach(model.visibleItems) { item in
                            GridTile(item: item, controller: controller)
                                .frame(height: IslandUI.tileHeight)
                        }
                    }
                    .padding(.top, 4)
                } else {
                    ForEach(model.visibleItems) { item in
                        ItemRow(item: item, controller: controller)
                            .frame(height: IslandUI.rowHeight)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .mask {
            // 内容超出时底部渐隐，提示还能往下滚
            if ui.listOverflows(model: model) {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
            } else {
                Color.black
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                if model.waitingCount > 0 {
                    FooterStat(color: .pink, value: model.waitingCount, label: "等你")
                }
                FooterStat(color: .orange, value: model.runningCount, label: "运行")
                if model.backgroundCount > 0 {
                    FooterStat(color: AgentState.backgroundTint, value: model.backgroundCount, label: "后台")
                }
                FooterStat(color: .green, value: model.unseenDoneCount, label: "未看")
                FooterStat(color: .gray, value: model.agentCount, label: "共")
            }
            Spacer(minLength: 8)
            Button {
                IslandCursor.reset()
                withAnimation(IslandUI.expandAnimation) { settings.islandGrid.toggle() }
                IslandCursor.apply()
            } label: {
                Image(systemName: settings.islandGrid ? "list.bullet" : "square.grid.3x2")
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(IslandButtonStyle(shape: .circle))
            .help(settings.islandGrid ? "切换为列表" : "切换为网格")
            Button { controller.newTerminal() } label: {
                Image(systemName: "terminal.fill").frame(width: 30, height: 30)
            }
            .buttonStyle(IslandButtonStyle(shape: .circle))
            .help("新建终端")
            .accessibilityLabel("新建终端")
            Button { controller.openMain() } label: {
                HStack(spacing: 5) {
                    Text("主界面")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                }
                .padding(.horizontal, 14)
                .frame(height: 30)
            }
            .buttonStyle(IslandButtonStyle(shape: .capsule))
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.horizontal, 14)
        }
    }

    @ViewBuilder private var menu: some View {
        Button("打开主界面…") { controller.openMain() }
        Button("区域截图（\(settings.screenshotShortcut.displayString)）") { controller.takeScreenshot() }
        Divider()
        Toggle("显示没有 agent 的终端", isOn: $settings.showShells)
        Button("全部标为已查看") { model.markAllSeen() }
        Divider()
        Button("退出 NotchDeck") { NSApp.terminate(nil) }
    }
}

// MARK: - 行

struct ItemRow: View {
    let item: TermItem
    let controller: IslandController
    @State private var hover = false

    var body: some View {
        Button { controller.open(item) } label: {
            HStack(spacing: 10) {
                StateIcon(state: item.state).frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.project)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        if item.agent != .none {
                            Text(item.agent.rawValue)
                                .font(.system(size: 9, weight: .medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !item.title.isEmpty, item.title != item.project {
                        Text(item.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    HStack(spacing: 5) {
                        // 悬停时让位给「打开目录」按钮
                        if item.state == .background && item.unseen {
                            Circle().fill(AgentState.backgroundTint).frame(width: 6, height: 6)
                        }
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(statusText(now: ctx.date))
                                .font(.system(size: 11, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(statusColor)
                            if item.state == .background {
                                Text(item.unseen ? "回合已结束 · 未看" : "回合已结束")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .opacity(hover ? 0 : 1)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(hover ? 0.10 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if hover {
                OpenDirButton(item: item, controller: controller)
                    .padding(.trailing, 8)
            }
        }
        .onHover { hover = $0; IslandCursor.hoverClickable($0) }
        .contextMenu { ItemMenu(item: item, controller: controller) }
    }

    private func statusText(now: Date) -> String {
        let d = formatDuration(now.timeIntervalSince(item.since))
        switch item.state {
        case .waiting: return "等你处理 \(d)"
        case .running: return "运行中 \(d)"
        case .background: return "后台 \(item.bgDetail ?? "任务") · \(d)"
        case .doneUnseen: return "完成 \(d)前"
        case .idle: return "空闲"
        case .shell: return ""
        }
    }

    private var statusColor: Color { item.state.color }
}

/// 网格视图的小卡片：状态、目录、agent、时长；会话标题放在悬停提示里。
struct GridTile: View {
    let item: TermItem
    let controller: IslandController
    @State private var hover = false

    var body: some View {
        Button { controller.open(item) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    StateIcon(state: item.state).frame(width: 13, height: 13)
                    Text(item.project)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if item.needsAttention && !hover {
                        Circle().fill(item.state == .waiting ? Color.pink : (item.state == .doneUnseen ? Color.green : AgentState.backgroundTint))
                            .frame(width: 6, height: 6)
                    }
                }
                HStack(spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(shortStatus(now: ctx.date))
                            .font(.system(size: 10, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(item.state.color)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if item.agent != .none {
                        Text(item.agent.rawValue)
                            .font(.system(size: 8, weight: .medium))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(hover ? 0.13 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(item.needsAttention ? item.state.color.opacity(0.5) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hover {
                OpenDirButton(item: item, controller: controller, compact: true)
                    .padding(.top, 6).padding(.trailing, 6)
            }
        }
        .onHover { hover = $0; IslandCursor.hoverClickable($0) }
        .contextMenu { ItemMenu(item: item, controller: controller) }
        .help(item.title.isEmpty ? item.project : item.title)
    }

    private func shortStatus(now: Date) -> String {
        let d = formatDuration(now.timeIntervalSince(item.since))
        switch item.state {
        case .waiting: return "等你 \(d)"
        case .running: return "运行 \(d)"
        case .background: return "后台 \(d)"
        case .doneUnseen: return "完成 \(d)前"
        case .idle: return "空闲"
        case .shell: return "终端"
        }
    }
}

/// 悬停时出现的「用编辑器打开目录」按钮。
struct OpenDirButton: View {
    let item: TermItem
    let controller: IslandController
    var compact = false
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Button { controller.openDirectory(item) } label: {
            HStack(spacing: 4) {
                Image(systemName: "folder")
                if !compact { Text(EditorLauncher.currentName).lineLimit(1) }
            }
            .padding(.horizontal, compact ? 0 : 10)
            .frame(width: compact ? 24 : nil, height: compact ? 24 : 26)
        }
        .buttonStyle(IslandButtonStyle(shape: compact ? .circle : .capsule))
        .help("用 \(EditorLauncher.currentName) 打开目录")
    }
}

/// 行 / 卡片的右键菜单。
struct ItemMenu: View {
    let item: TermItem
    let controller: IslandController
    var body: some View {
        Button("打开终端") { controller.open(item) }
        Button("用 \(EditorLauncher.currentName) 打开目录") { controller.openDirectory(item) }
        Button("在 Finder 中显示") { controller.openDirectory(item, inFinder: true) }
    }
}

struct FlashRow: View {
    let event: FlashEvent
    var body: some View {
        let item = event.item
        let title: String
        let icon: String
        let tint: Color
        let subtitle: String?
        let subtitleColor: Color
        switch event.kind {
        case .waiting:
            title = "\(item.project) 等你处理"
            icon = "flag.circle.fill"
            tint = .pink
            subtitle = item.title.isEmpty ? "等待你选择或确认" : item.title
            subtitleColor = .pink
        case .turnEnded:
            title = "\(item.project) 回合结束"
            icon = "bell.circle.fill"
            tint = AgentState.backgroundTint
            subtitle = "后台 \(item.bgDetail ?? "任务") 仍在运行"
            subtitleColor = AgentState.backgroundTint
        case .completed:
            title = "\(item.project) 已完成"
            icon = "checkmark.circle.fill"
            tint = .green
            subtitle = item.title.isEmpty ? nil : item.title
            subtitleColor = .secondary
        }
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11)).foregroundStyle(subtitleColor)
                }
            }
            .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
        .contentShape(Rectangle())
        .onHover { IslandCursor.hoverClickable($0) }
        .onDisappear { IslandCursor.reset(); IslandCursor.apply() }
    }
}

struct ErrorRow: View {
    let message: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isPermission ? "lock.fill" : "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 1) {
                Text(isPermission ? "需要授权读取「终端」" : "读取终端状态失败")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(isPermission ? "系统设置 → 隐私与安全性 → 自动化 → 允许控制「终端」" : message)
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
    }
    private var isPermission: Bool { TerminalProbe.isPermissionError(message) }
}

struct StateIcon: View {
    let state: AgentState
    var body: some View {
        switch state {
        case .waiting:
            Image(systemName: "flag.fill").resizable().scaledToFit().foregroundStyle(.pink)
        case .running:
            Spinner(color: .orange)
        case .background:
            Spinner(color: AgentState.backgroundTint, period: 2.2, dashed: true)
        case .doneUnseen:
            Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(.green)
        case .idle:
            Image(systemName: "circle").resizable().foregroundStyle(.secondary)
        case .shell:
            Image(systemName: "terminal").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

struct Spinner: View {
    let color: Color
    var period: Double = 0.9
    var dashed: Bool = false
    @State private var spin = false
    var body: some View {
        Circle()
            .trim(from: 0.15, to: 0.85)
            .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: dashed ? [2.5, 3.5] : []))
            .rotationEffect(.degrees(spin ? 360 : 0))
            .animation(.linear(duration: period).repeatForever(autoreverses: false), value: spin)
            .onAppear { spin = true }
    }
}

func formatDuration(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m\(String(format: "%02d", s % 60))s" }
    return "\(s / 3600)h\(String(format: "%02d", (s % 3600) / 60))m"
}

struct FooterStat: View {
    let color: Color
    let value: Int
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(.secondary)
            Text("\(value)").foregroundStyle(.white.opacity(0.9)).monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
    }
}

struct IslandButtonStyle: ButtonStyle {
    enum Shape { case circle, capsule }
    var shape: Shape = .capsule

    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration, shape: shape)
    }

    private struct HoverLabel: View {
        let configuration: ButtonStyleConfiguration
        let shape: Shape
        @State private var hover = false
        var body: some View {
            let fill = Color.white.opacity(configuration.isPressed ? 0.22 : (hover ? 0.16 : 0.09))
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(configuration.isPressed ? 0.6 : 0.9))
                .background {
                    if shape == .circle { Circle().fill(fill) } else { Capsule().fill(fill) }
                }
                .contentShape(Rectangle())
                .onHover { hover = $0; IslandCursor.hoverClickable($0) }
        }
    }
}

extension AgentState {
    static let backgroundTint = Color(red: 0.35, green: 0.72, blue: 1.0)
}
