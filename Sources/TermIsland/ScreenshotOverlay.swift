import AppKit

/// 单块屏幕的冻结截图快照。
struct ScreenCaptureSlice {
    let screen: NSScreen
    let cgImage: CGImage
    let logicalSize: CGSize
}

/// 选区裁剪与点击阈值纯逻辑（独立抽离便于自测）。
enum ScreenshotCropper {
    /// 拖拽距离小于该阈值（逻辑点）视为单击 → 截取当前屏全屏。
    static let clickDragThreshold: CGFloat = 6

    static func isClick(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) < clickDragThreshold
    }

    /// selection == nil 表示全屏；否则按逻辑点坐标裁出对应像素子图。
    static func crop(
        cgImage: CGImage,
        logicalSize: CGSize,
        selection: CGRect?
    ) -> (cgImage: CGImage, logicalSize: CGSize)? {
        guard logicalSize.width > 0, logicalSize.height > 0,
              cgImage.width > 0, cgImage.height > 0 else { return nil }
        guard let selection else {
            return (cgImage, logicalSize)
        }
        let bounds = CGRect(origin: .zero, size: logicalSize)
        let clamped = selection.standardized.intersection(bounds)
        guard clamped.width >= 2, clamped.height >= 2 else { return nil }

        let scaleX = CGFloat(cgImage.width) / logicalSize.width
        let scaleY = CGFloat(cgImage.height) / logicalSize.height
        let pxRect = CGRect(
            x: (clamped.minX * scaleX).rounded(.down),
            y: (clamped.minY * scaleY).rounded(.down),
            width: max(1, (clamped.width * scaleX).rounded()),
            height: max(1, (clamped.height * scaleY).rounded())
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))

        guard pxRect.width >= 1, pxRect.height >= 1,
              let cropped = cgImage.cropping(to: pxRect) else { return nil }
        return (cropped, CGSize(width: CGFloat(cropped.width) / scaleX,
                                height: CGFloat(cropped.height) / scaleY))
    }

    static func encodePNG(cgImage: CGImage, logicalSize: CGSize) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = logicalSize
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - 全屏冻结选区浮层（拖拽选区 / 单击全屏 / 右键或 Esc 取消）

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class ScreenshotSelectionView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    let slice: ScreenCaptureSlice
    let onSelect: (ScreenCaptureSlice, CGRect?) -> Void
    let onCancel: () -> Void

    private var dragStart: CGPoint?
    private var isDragging = false
    private var selectionRect: CGRect = .zero
    private var showHint: Bool

    init(
        slice: ScreenCaptureSlice,
        showHint: Bool,
        onSelect: @escaping (ScreenCaptureSlice, CGRect?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.slice = slice
        self.showHint = showHint
        self.onSelect = onSelect
        self.onCancel = onCancel
        super.init(frame: CGRect(origin: .zero, size: slice.logicalSize))
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .high

        // 1. 冻结的屏幕原图
        ScreenshotRenderer.drawFlippedSafe(slice.cgImage, in: bounds, ctx: ctx)

        // 2. 半透明暗遮罩（拖拽时用 evenOdd 挖空选区）
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
        if isDragging && selectionRect.width >= 1 && selectionRect.height >= 1 {
            let mask = CGMutablePath()
            mask.addRect(bounds)
            mask.addRect(selectionRect)
            ctx.addPath(mask)
            ctx.fillPath(using: .evenOdd)

            // 选区外暗描边 + 内亮边框，浅色/深色背景都清晰可见
            ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55))
            ctx.setLineWidth(3)
            ctx.stroke(selectionRect)
            ctx.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.72, blue: 1.0, alpha: 0.98))
            ctx.setLineWidth(1.5)
            ctx.stroke(selectionRect)

            drawSizeBadge(for: selectionRect)
        } else {
            ctx.fill(bounds)
            if showHint {
                drawTopHint()
            }
        }
        ctx.restoreGState()
    }

    private func drawTopHint() {
        let text = "拖拽框选区域  ·  单击截全屏  ·  右键 / Esc 取消"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95),
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 18
        let padY: CGFloat = 9
        let pillW = size.width + padX * 2
        let pillH = size.height + padY * 2
        let pillRect = CGRect(x: (bounds.width - pillW) / 2, y: 54, width: pillW, height: pillH)

        let path = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
        NSColor.black.withAlphaComponent(0.76).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 1
        path.stroke()

        (text as NSString).draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY), withAttributes: attrs)
    }

    private func drawSizeBadge(for rect: CGRect) {
        let scaleX = CGFloat(slice.cgImage.width) / max(slice.logicalSize.width, 1)
        let scaleY = CGFloat(slice.cgImage.height) / max(slice.logicalSize.height, 1)
        let pxW = Int((rect.width * scaleX).rounded())
        let pxH = Int((rect.height * scaleY).rounded())
        let text = "\(pxW) × \(pxH)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let sz = (text as NSString).size(withAttributes: attrs)
        let badgeW = sz.width + 14
        let badgeH = sz.height + 6
        let y = rect.minY >= badgeH + 8 ? rect.minY - badgeH - 6 : rect.minY + 6
        let x = min(max(6, rect.minX), bounds.width - badgeW - 6)
        let badgeRect = CGRect(x: x, y: y, width: badgeW, height: badgeH)

        let path = NSBezierPath(roundedRect: badgeRect, xRadius: 6, yRadius: 6)
        NSColor.black.withAlphaComponent(0.78).setFill()
        path.fill()
        (text as NSString).draw(at: NSPoint(x: badgeRect.minX + 7, y: badgeRect.minY + 3), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
        isDragging = false
        selectionRect = .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let cur = convert(event.locationInWindow, from: nil)
        if !isDragging && !ScreenshotCropper.isClick(from: start, to: cur) {
            isDragging = true
        }
        if isDragging {
            let shift = event.modifierFlags.contains(.shift)
            selectionRect = AnnotationGeometry.normalizedRect(from: start, to: cur, square: shift)
                .intersection(bounds)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else { return }
        let cur = convert(event.locationInWindow, from: nil)
        let dragging = isDragging || !ScreenshotCropper.isClick(from: start, to: cur)
        dragStart = nil
        isDragging = false

        if !dragging {
            // 鼠标轻点一下：默认截取当前屏幕全屏
            onSelect(slice, nil)
            return
        }
        let shift = event.modifierFlags.contains(.shift)
        let rect = AnnotationGeometry.normalizedRect(from: start, to: cur, square: shift)
            .intersection(bounds)
        if rect.width >= 2 && rect.height >= 2 {
            onSelect(slice, rect)
        } else {
            onSelect(slice, nil)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }
}

@MainActor
final class ScreenshotOverlayController {
    static let shared = ScreenshotOverlayController()

    private var windows: [OverlayWindow] = []
    private var slices: [ScreenCaptureSlice] = []
    private var keyMonitor: Any?
    private var onFinish: (((cgImage: CGImage, logicalSize: CGSize)?) -> Void)?

    var isVisible: Bool { !windows.isEmpty }

    private init() {}

    func cancelIfOpen() {
        guard !windows.isEmpty else { return }
        finish(with: nil)
    }

    func present(
        slices: [ScreenCaptureSlice],
        onFinish: @escaping ((cgImage: CGImage, logicalSize: CGSize)?) -> Void
    ) {
        dismissWindows()
        guard !slices.isEmpty else {
            onFinish(nil)
            return
        }
        self.slices = slices
        self.onFinish = onFinish

        let mouseLoc = NSEvent.mouseLocation
        var keyWindow: OverlayWindow?

        for slice in slices {
            let isMouseScreen = slice.screen.frame.contains(mouseLoc)
            let w = OverlayWindow(
                contentRect: slice.screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.isOpaque = true
            w.backgroundColor = .black
            w.hasShadow = false
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.ignoresMouseEvents = false

            let view = ScreenshotSelectionView(
                slice: slice,
                showHint: isMouseScreen || slices.count == 1,
                onSelect: { [weak self] selectedSlice, rect in
                    self?.complete(slice: selectedSlice, selection: rect)
                },
                onCancel: { [weak self] in
                    self?.finish(with: nil)
                }
            )
            w.contentView = view
            w.setFrame(slice.screen.frame, display: true)
            w.orderFrontRegardless()
            windows.append(w)
            if isMouseScreen { keyWindow = w }
        }

        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        (keyWindow ?? windows.first)?.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.set()
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !self.windows.isEmpty else { return event }
            if event.keyCode == 53 { // Esc 取消
                self.finish(with: nil)
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 { // 回车：截当前鼠标所在屏全屏
                let loc = NSEvent.mouseLocation
                if let slice = self.slices.first(where: { $0.screen.frame.contains(loc) }) ?? self.slices.first {
                    self.complete(slice: slice, selection: nil)
                } else {
                    self.finish(with: nil)
                }
                return nil
            }
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
    }

    private func complete(slice: ScreenCaptureSlice, selection: CGRect?) {
        let result = ScreenshotCropper.crop(
            cgImage: slice.cgImage,
            logicalSize: slice.logicalSize,
            selection: selection
        )
        finish(with: result)
    }

    private func finish(with result: (cgImage: CGImage, logicalSize: CGSize)?) {
        let callback = onFinish
        onFinish = nil
        dismissWindows()
        callback?(result)
    }

    private func dismissWindows() {
        removeKeyMonitor()
        NSCursor.arrow.set()
        for w in windows {
            w.orderOut(nil)
            w.contentView = nil
        }
        windows.removeAll()
        slices.removeAll()
    }
}
