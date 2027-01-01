import AppKit
import Combine
import SwiftUI

/// 刘海区域的尺寸信息。
struct NotchMetrics: Equatable {
    var screenFrame: NSRect
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var hasNotch: Bool

    static func current() -> NotchMetrics {
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens[0]
        let f = screen.frame
        if screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return NotchMetrics(screenFrame: f,
                                notchWidth: f.width - l.width - r.width,
                                notchHeight: screen.safeAreaInsets.top,
                                hasNotch: true)
        }
        // 没有刘海的屏幕：在菜单栏中间放一个药丸
        return NotchMetrics(screenFrame: f, notchWidth: 160,
                            notchHeight: max(NSStatusBar.system.thickness, 24), hasNotch: false)
    }
}

/// 灵动岛的界面状态与尺寸计算。
@MainActor
final class IslandUI: ObservableObject {
    @Published var metrics = NotchMetrics.current()
    @Published var expanded = false

    static let canvasWidth: CGFloat = 560

    /// 窗口画布：宽度固定，高度 = 屏幕高度 × 设置里的比例（透明部分不接收鼠标）。
    var canvas: NSSize {
        let f = max(0.3, min(0.95, AppSettings.shared.islandMaxFraction))
        return NSSize(width: Self.canvasWidth, height: (metrics.screenFrame.height * f).rounded())
    }

    /// 展开时列表内容是否超出可视高度（用于底部渐隐提示）。
    func listOverflows(model: StatusModel) -> Bool {
        fullExpandedHeight(model: model) > canvas.height
    }

    static let gridColumns = 3
    static let tileHeight: CGFloat = 58
    static let gridGap: CGFloat = 8

    /// 展开后内容的完整高度（未裁剪）：刘海 + 错误行 + 列表/网格 + 底栏。
    func fullExpandedHeight(model: StatusModel) -> CGFloat {
        let n = model.visibleItems.count
        let errorH: CGFloat = model.lastError != nil ? Self.rowHeight : 0
        let body: CGFloat
        if AppSettings.shared.islandGrid && n > 0 {
            let rows = (n + Self.gridColumns - 1) / Self.gridColumns
            body = CGFloat(rows) * Self.tileHeight + CGFloat(rows - 1) * Self.gridGap + 6
        } else {
            body = CGFloat(max(n, 1)) * Self.rowHeight
        }
        return metrics.notchHeight + errorH + body + 14 + Self.footerHeight
    }
    static let sideWidth: CGFloat = 62

    /// 任一侧需要放两组计数时加宽，保持刘海两侧对称不拥挤。
    static func side(_ model: StatusModel) -> CGFloat {
        let leftDouble = model.runningCount > 0 && model.backgroundCount > 0 && AppSettings.shared.showBackgroundCount
        let rightDouble = model.waitingCount > 0 && (model.doneCount > 0 || model.turnEndUnseenCount > 0)
        return (leftDouble || rightDouble) ? 92 : sideWidth
    }
    static let rowHeight: CGFloat = 46
    static let expandedWidth: CGFloat = 500

    static let footerHeight: CGFloat = 50
    static let expandAnimation = Animation.spring(response: 0.32, dampingFraction: 0.8)
    static let collapseAnimation = Animation.spring(response: 0.2, dampingFraction: 1.0)

    func size(model: StatusModel) -> CGSize {
        let m = metrics
        if expanded {
            return CGSize(width: Self.expandedWidth, height: min(fullExpandedHeight(model: model), canvas.height))
        }
        if model.flash != nil {
            return CGSize(width: 440, height: m.notchHeight + 52)
        }
        let side = (model.agentCount > 0 || model.lastError != nil) ? Self.side(model) : 0
        return CGSize(width: m.notchWidth + side * 2, height: m.notchHeight)
    }

    /// 当前形状在屏幕坐标中的矩形，用于鼠标命中判断。
    func shapeRect(model: StatusModel) -> NSRect {
        let s = size(model: model)
        let f = metrics.screenFrame
        return NSRect(x: f.midX - s.width / 2, y: f.maxY - s.height, width: s.width, height: s.height)
    }

    /// 折叠状态下触发展开的区域：只有顶部灵动岛本体（刘海高度），不含下方的完成提示条。
    func expandHitRect(model: StatusModel) -> NSRect {
        let s = shapeRect(model: model)
        let h = metrics.notchHeight
        return NSRect(x: s.minX, y: s.maxY - h, width: s.width, height: h)
    }
}

/// 灵动岛面板不会成为 key window，系统不替它管理光标（会残留下层终端的 I 形光标）。
/// 这里自己接管：岛内默认箭头，悬停在可点击元素上时手形。
@MainActor
enum IslandCursor {
    private static var clickableHovers = 0

    static func hoverClickable(_ on: Bool) {
        clickableHovers = max(0, clickableHovers + (on ? 1 : -1))
        apply()
    }

    static func reset() { clickableHovers = 0 }

    static func apply() {
        (clickableHovers > 0 ? NSCursor.pointingHand : NSCursor.arrow).set()
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class IslandController {
    let model = StatusModel()
    let ui = IslandUI()
    private var panel: IslandPanel!
    private var monitors: [Any] = []
    private var collapseWork: DispatchWorkItem?
    private var lastShapeSize: CGSize?
    private var cancellables = Set<AnyCancellable>()
    private lazy var mainWindow = MainWindowController(model: model)

    func start() {
        let panel = IslandPanel(contentRect: .zero,
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        let host = NSHostingView(rootView: IslandView(model: model, ui: ui, controller: self))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        layoutPanel()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.ui.metrics = NotchMetrics.current()
                self?.layoutPanel()
            }
        }

        let handler: (NSEvent) -> Void = { [weak self] _ in
            Task { @MainActor in self?.updateHover() }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in
            handler(e); return e
        }) {
            monitors.append(l)
        }
        // 仅在面板尺寸实际变化时重新判断命中区域，避免每轮刷新空跑。
        model.$items.map { _ in () }
            .merge(with: model.$flash.map { _ in () }, model.$lastError.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let s = self.ui.size(model: self.model)
                guard s != self.lastShapeSize else { return }
                self.lastShapeSize = s
                self.updateHover()
            }
            .store(in: &cancellables)

        model.start()
        ScreenshotManager.shared.onBeforeCapture = { [weak self] in
            guard let self else { return false }
            let wasExpanded = self.ui.expanded
            if wasExpanded { self.collapseNow() }
            return wasExpanded
        }
        ScreenshotManager.shared.start()
        if AppSettings.shared.translateEngine == .fastOCR {
            ScreenshotOCR.warmUpInBackground(target: AppSettings.shared.translateTarget)
        }

        // 最大高度设置变化时重新布置窗口画布
        AppSettings.shared.$islandMaxFraction
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutPanel() }
            .store(in: &cancellables)

        // 调试：TI_DEBUG_SECTION=设置 等，后台打开主界面并把窗口号写到 /tmp/termisland-debug-window
        if let name = ProcessInfo.processInfo.environment["TI_DEBUG_SECTION"],
           let sec = MainSection.allCases.first(where: { $0.rawValue == name || "\($0)" == name }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self else { return }
                self.mainWindow.showInBackground(section: sec)
                if let n = self.mainWindow.windowNumber {
                    try? "\(n)".write(toFile: "/tmp/termisland-debug-window", atomically: true, encoding: .utf8)
                }
            }
        }
    }

    private func layoutPanel() {
        let f = ui.metrics.screenFrame
        let c = ui.canvas
        panel.setFrame(NSRect(x: f.midX - c.width / 2, y: f.maxY - c.height, width: c.width, height: c.height),
                       display: true)
    }

    /// 调试：TI_DEBUG_EXPANDED=1 时灵动岛保持展开，便于截图验证。
    private let debugPinned = ProcessInfo.processInfo.environment["TI_DEBUG_EXPANDED"] == "1"

    private func updateHover() {
        if debugPinned {
            if !ui.expanded { ui.expanded = true }
            try? "\(panel.windowNumber)".write(toFile: "/tmp/termisland-debug-panel", atomically: true, encoding: .utf8)
            return
        }
        let p = NSEvent.mouseLocation
        let inside = ui.shapeRect(model: model).insetBy(dx: -2, dy: -2).contains(p)
        panel.ignoresMouseEvents = !inside
        if inside {
            IslandCursor.apply()
            collapseWork?.cancel()
            collapseWork = nil
            // 折叠时只有鼠标进入顶部灵动岛本体才展开；提示条上只响应点击，不展开整个列表
            if !ui.expanded, ui.expandHitRect(model: model).insetBy(dx: -2, dy: -2).contains(p) {
                withAnimation(IslandUI.expandAnimation) { ui.expanded = true }
            }
        } else {
            IslandCursor.reset()
        }
        if !inside, ui.expanded, collapseWork == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.collapseWork = nil
                withAnimation(IslandUI.collapseAnimation) { self.ui.expanded = false }
                self.updateHover()
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + AppSettings.shared.collapseDelay, execute: work)
        }
    }

    func open(_ item: TermItem) {
        model.open(item)
        collapseWork?.cancel()
        collapseWork = nil
        withAnimation(IslandUI.collapseAnimation) { ui.expanded = false }
    }

    /// 用默认编辑器（或 Finder）打开会话目录，并收起灵动岛。
    func openDirectory(_ item: TermItem, inFinder: Bool = false) {
        if inFinder { EditorLauncher.revealInFinder(item) } else { EditorLauncher.open(item) }
        collapseWork?.cancel()
        collapseWork = nil
        withAnimation(IslandUI.collapseAnimation) { ui.expanded = false }
    }

    private func collapseNow() {
        collapseWork?.cancel()
        collapseWork = nil
        withAnimation(IslandUI.collapseAnimation) { ui.expanded = false }
    }

    func takeScreenshot() {
        ScreenshotManager.shared.capture()
    }

    func newTerminal() {
        TerminalProbe.newWindow()
        collapseNow()
    }

    func openMain(_ section: MainSection = .sessions) {
        collapseWork?.cancel()
        collapseWork = nil
        withAnimation(IslandUI.collapseAnimation) { ui.expanded = false }
        mainWindow.show(section: section)
    }
}
