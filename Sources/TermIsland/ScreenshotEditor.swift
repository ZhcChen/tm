import AppKit
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 标注模型（以原图逻辑点为坐标系，左上角为原点）

enum AnnotationTool: Int, CaseIterable, Identifiable {
    case rect = 1
    case ellipse = 2
    case arrow = 3
    case freehand = 4
    case text = 5
    case mosaic = 6

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .rect: return "矩形"
        case .ellipse: return "圆圈"
        case .arrow: return "箭头"
        case .freehand: return "画笔"
        case .text: return "文字"
        case .mosaic: return "马赛克"
        }
    }

    var icon: String {
        switch self {
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .freehand: return "scribble.variable"
        case .text: return "textformat"
        case .mosaic: return "checkerboard.rectangle"
        }
    }

    var shortcutHint: String { "\(rawValue)" }
}

struct AnnotationColor: Equatable, Identifiable, Sendable {
    let id: String
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat

    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var swiftUIColor: Color { Color(red: r, green: g, blue: b) }

    static let presets: [AnnotationColor] = [
        AnnotationColor(id: "red", r: 1.0, g: 0.23, b: 0.19),
        AnnotationColor(id: "orange", r: 1.0, g: 0.58, b: 0.0),
        AnnotationColor(id: "yellow", r: 1.0, g: 0.84, b: 0.04),
        AnnotationColor(id: "green", r: 0.20, g: 0.78, b: 0.35),
        AnnotationColor(id: "blue", r: 0.04, g: 0.52, b: 1.0),
        AnnotationColor(id: "white", r: 1.0, g: 1.0, b: 1.0),
    ]

    static let defaultColor = presets[0]
}

enum StrokePreset: Int, CaseIterable, Identifiable {
    case thin = 0
    case medium = 1
    case thick = 2

    var id: Int { rawValue }

    var lineWidth: CGFloat {
        switch self {
        case .thin: return 2.5
        case .medium: return 4.5
        case .thick: return 7.5
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .thin: return 16
        case .medium: return 22
        case .thick: return 30
        }
    }

    var mosaicBlock: CGFloat {
        switch self {
        case .thin: return 10
        case .medium: return 16
        case .thick: return 24
        }
    }

    var dotDiameter: CGFloat {
        switch self {
        case .thin: return 5
        case .medium: return 8
        case .thick: return 11
        }
    }

    var label: String {
        switch self {
        case .thin: return "细"
        case .medium: return "中"
        case .thick: return "粗"
        }
    }
}

enum AnnotationItem: Equatable, Identifiable {
    case rect(id: UUID = UUID(), rect: CGRect, color: AnnotationColor, lineWidth: CGFloat)
    case ellipse(id: UUID = UUID(), rect: CGRect, color: AnnotationColor, lineWidth: CGFloat)
    case arrow(id: UUID = UUID(), start: CGPoint, end: CGPoint, color: AnnotationColor, lineWidth: CGFloat)
    case freehand(id: UUID = UUID(), points: [CGPoint], color: AnnotationColor, lineWidth: CGFloat)
    case mosaic(id: UUID = UUID(), rect: CGRect, blockSize: CGFloat)
    case text(id: UUID = UUID(), origin: CGPoint, text: String, color: AnnotationColor, fontSize: CGFloat)

    var id: UUID {
        switch self {
        case .rect(let id, _, _, _),
             .ellipse(let id, _, _, _),
             .arrow(let id, _, _, _, _),
             .freehand(let id, _, _, _),
             .mosaic(let id, _, _),
             .text(let id, _, _, _, _):
            return id
        }
    }
}

/// 几何辅助函数（独立提取方便自测）。
enum AnnotationGeometry {
    static func normalizedRect(from a: CGPoint, to b: CGPoint, square: Bool = false) -> CGRect {
        var dx = b.x - a.x
        var dy = b.y - a.y
        if square {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }
        let end = CGPoint(x: a.x + dx, y: a.y + dy)
        return CGRect(
            x: min(a.x, end.x),
            y: min(a.y, end.y),
            width: abs(end.x - a.x),
            height: abs(end.y - a.y)
        )
    }

    static func snappedEnd(from start: CGPoint, to end: CGPoint, snap45: Bool) -> CGPoint {
        guard snap45 else { return end }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let dist = hypot(dx, dy)
        guard dist > 0 else { return end }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        return CGPoint(x: start.x + cos(angle) * dist, y: start.y + sin(angle) * dist)
    }
}

@MainActor
final class AnnotationSession: ObservableObject {
    @Published var tool: AnnotationTool = .ellipse
    @Published var color: AnnotationColor = .defaultColor
    @Published var stroke: StrokePreset = .medium
    @Published private(set) var items: [AnnotationItem] = []
    @Published private(set) var redoStack: [AnnotationItem] = []
    @Published var draft: AnnotationItem?
    @Published var statusMessage: String?
    @Published var statusIsError = false
    @Published var translationService: TranslationServiceState = .checking
    @Published var isTranslating = false
    @Published var translationProgress: String?
    @Published var translationOverlays: [TranslationOverlay] = []
    @Published var showTranslation = false

    var canUndo: Bool { !items.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var hasTranslation: Bool { !translationOverlays.isEmpty }

    func append(_ item: AnnotationItem) {
        items.append(item)
        redoStack.removeAll()
    }

    func undo() {
        guard let last = items.popLast() else { return }
        redoStack.append(last)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        items.append(next)
    }

    func clear() {
        guard !items.isEmpty else { return }
        items.removeAll()
        redoStack.removeAll()
    }
}

// MARK: - 统一渲染引擎（预览与高清 PNG 导出共用）

enum ScreenshotRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func makeMosaicImage(from cgImage: CGImage, pixelScale: CGFloat) -> CGImage? {
        let ciImage = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(max(4, pixelScale), forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: ciImage.extent) else { return nil }
        return ciContext.createCGImage(output, from: ciImage.extent)
    }

    /// 在已翻转为左上角原点的 CGContext 中安全绘制正向 CGImage。
    static func drawFlippedSafe(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    /// 绘制所有标注（假设 ctx 已按左上角原点 + 逻辑点坐标设置好 CTM）。
    static func drawAnnotations(
        _ items: [AnnotationItem],
        draft: AnnotationItem? = nil,
        canvasSize: CGSize,
        mosaicProvider: (CGFloat) -> CGImage?,
        in ctx: CGContext
    ) {
        let all = draft.map { items + [$0] } ?? items
        for item in all {
            draw(item, canvasSize: canvasSize, mosaicProvider: mosaicProvider, in: ctx)
        }
    }

    private static func draw(
        _ item: AnnotationItem,
        canvasSize: CGSize,
        mosaicProvider: (CGFloat) -> CGImage?,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch item {
        case .rect(_, let rect, let color, let lineWidth):
            guard rect.width >= 1 || rect.height >= 1 else { return }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineJoin(.round)
            let r = min(4, min(rect.width, rect.height) * 0.15)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.strokePath()

        case .ellipse(_, let rect, let color, let lineWidth):
            guard rect.width >= 1 || rect.height >= 1 else { return }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.strokeEllipse(in: rect)

        case .arrow(_, let start, let end, let color, let lineWidth):
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length >= 4 else { return }

            let angle = atan2(dy, dx)
            let headLen = min(length * 0.65, max(14, lineWidth * 3.8))
            let wingAngle: CGFloat = .pi / 6.5
            let base = CGPoint(
                x: end.x - cos(angle) * (headLen * 0.72),
                y: end.y - sin(angle) * (headLen * 0.72)
            )
            let leftWing = CGPoint(
                x: end.x - cos(angle - wingAngle) * headLen,
                y: end.y - sin(angle - wingAngle) * headLen
            )
            let rightWing = CGPoint(
                x: end.x - cos(angle + wingAngle) * headLen,
                y: end.y - sin(angle + wingAngle) * headLen
            )

            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineCap(.round)
            ctx.move(to: start)
            ctx.addLine(to: base)
            ctx.strokePath()

            ctx.setFillColor(color.cgColor)
            ctx.move(to: end)
            ctx.addLine(to: leftWing)
            ctx.addLine(to: base)
            ctx.addLine(to: rightWing)
            ctx.closePath()
            ctx.fillPath()

        case .freehand(_, let points, let color, let lineWidth):
            guard !points.isEmpty else { return }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            if points.count == 1 {
                let p = points[0]
                ctx.setFillColor(color.cgColor)
                ctx.fillEllipse(in: CGRect(x: p.x - lineWidth / 2, y: p.y - lineWidth / 2, width: lineWidth, height: lineWidth))
            } else {
                ctx.move(to: points[0])
                for i in 1..<points.count {
                    let prev = points[i - 1]
                    let cur = points[i]
                    let mid = CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2)
                    ctx.addQuadCurve(to: mid, control: prev)
                }
                if let last = points.last { ctx.addLine(to: last) }
                ctx.strokePath()
            }

        case .mosaic(_, let rect, let blockSize):
            let clipped = rect.intersection(CGRect(origin: .zero, size: canvasSize))
            guard clipped.width >= 1, clipped.height >= 1 else { return }
            if let mosaic = mosaicProvider(blockSize) {
                ctx.clip(to: clipped)
                drawFlippedSafe(mosaic, in: CGRect(origin: .zero, size: canvasSize), ctx: ctx)
            } else {
                ctx.setFillColor(CGColor(gray: 0.15, alpha: 0.92))
                ctx.fill(clipped)
            }

        case .text(_, let origin, let text, let color, let fontSize):
            guard !text.isEmpty else { return }
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.75)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 3
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: color.nsColor,
                .shadow: shadow,
            ]
            let attr = NSAttributedString(string: text, attributes: attrs)
            let maxW = max(40, canvasSize.width - origin.x - 8)
            let rect = CGRect(x: origin.x, y: origin.y, width: maxW, height: max(40, canvasSize.height - origin.y))
            attr.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
    }

    /// 按原图真实像素分辨率高清合成最终 PNG 数据（先叠翻译覆盖层，再叠用户手绘标注）。
    static func renderPNG(
        baseImage: CGImage,
        canvasSize: CGSize,
        items: [AnnotationItem],
        translationOverlays: [TranslationOverlay] = []
    ) -> Data? {
        let pxW = baseImage.width
        let pxH = baseImage.height
        guard pxW > 0, pxH > 0, canvasSize.width > 0, canvasSize.height > 0 else { return nil }

        let scaleX = CGFloat(pxW) / canvasSize.width
        let scaleY = CGFloat(pxH) / canvasSize.height
        var mosaicCache: [CGFloat: CGImage] = [:]

        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // 先绘制原图（标准左下原点），再翻转为左上角逻辑点坐标绘制翻译与标注。
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: pxW, height: pxH))
        ctx.translateBy(x: 0, y: CGFloat(pxH))
        ctx.scaleBy(x: scaleX, y: -scaleY)

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        if !translationOverlays.isEmpty {
            drawTranslationOverlays(translationOverlays, canvasSize: canvasSize, in: ctx)
        }
        drawAnnotations(
            items,
            canvasSize: canvasSize,
            mosaicProvider: { block in
                if let cached = mosaicCache[block] { return cached }
                let img = makeMosaicImage(from: baseImage, pixelScale: block * max(scaleX, scaleY))
                if let img { mosaicCache[block] = img }
                return img
            },
            in: ctx
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let outImage = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: outImage)
        // 保持与原图一致的逻辑尺寸（Retina 2x PNG 正确保留 DPI）。
        rep.size = canvasSize
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - AppKit 交互画布（支持流畅绘图、Shift 约束、中文 IME 文本标注）

final class InlineAnnotationTextView: NSTextView {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // IME 组合输入期间放行所有按键，避免回车选词误提交。
        if !hasMarkedText() {
            if event.keyCode == 53 { // Escape
                onCancel?()
                return
            }
            if event.keyCode == 36 || event.keyCode == 76 { // Return / Numpad Enter
                if flags.contains(.shift) {
                    insertNewline(nil)
                    return
                }
                onCommit?()
                return
            }
        }
        super.keyDown(with: event)
    }
}

final class AnnotationCanvasView: NSView, NSTextViewDelegate {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    let baseCGImage: CGImage
    let canvasSize: CGSize
    let session: AnnotationSession

    private var dragStart: CGPoint?
    private var freehandPoints: [CGPoint] = []
    private var mosaicCache: [CGFloat: CGImage] = [:]
    private var activeTextView: InlineAnnotationTextView?
    private var activeTextOrigin: CGPoint = .zero

    init(cgImage: CGImage, canvasSize: CGSize, session: AnnotationSession) {
        self.baseCGImage = cgImage
        self.canvasSize = canvasSize
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: canvasSize))
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var displayScale: CGFloat {
        guard canvasSize.width > 0 else { return 1 }
        return bounds.width / canvasSize.width
    }

    private func toCanvasPoint(_ viewPoint: CGPoint) -> CGPoint {
        let s = max(displayScale, 0.0001)
        return CGPoint(
            x: max(0, min(canvasSize.width, viewPoint.x / s)),
            y: max(0, min(canvasSize.height, viewPoint.y / s))
        )
    }

    private func mosaicImage(blockSize: CGFloat) -> CGImage? {
        if let cached = mosaicCache[blockSize] { return cached }
        let pxScale = CGFloat(baseCGImage.width) / max(canvasSize.width, 1)
        guard let img = ScreenshotRenderer.makeMosaicImage(from: baseCGImage, pixelScale: blockSize * pxScale) else {
            return nil
        }
        mosaicCache[blockSize] = img
        return img
    }

    var isEditingText: Bool { activeTextView != nil }

    func syncActiveTextStyle() {
        guard let tv = activeTextView else { return }
        let scaledFont = NSFont.systemFont(ofSize: session.stroke.fontSize * displayScale, weight: .semibold)
        tv.font = scaledFont
        tv.textColor = session.color.nsColor
        tv.insertionPointColor = session.color.nsColor
        resizeActiveTextView()
    }

    func commitActiveText() {
        guard let tv = activeTextView else { return }
        let raw = tv.string.trimmingCharacters(in: .whitespacesAndNewlines)
        tv.removeFromSuperview()
        activeTextView = nil
        if !raw.isEmpty {
            session.append(.text(
                origin: activeTextOrigin,
                text: raw,
                color: session.color,
                fontSize: session.stroke.fontSize
            ))
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func cancelActiveText() {
        guard let tv = activeTextView else { return }
        tv.removeFromSuperview()
        activeTextView = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func resetCursorRects() {
        let cursor: NSCursor = session.tool == .text ? .iBeam : .crosshair
        addCursorRect(bounds, cursor: cursor)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .high
        let s = displayScale
        ctx.scaleBy(x: s, y: s)

        ScreenshotRenderer.drawFlippedSafe(baseCGImage, in: CGRect(origin: .zero, size: canvasSize), ctx: ctx)
        if session.showTranslation && !session.translationOverlays.isEmpty {
            ScreenshotRenderer.drawTranslationOverlays(session.translationOverlays, canvasSize: canvasSize, in: ctx)
        }
        ScreenshotRenderer.drawAnnotations(
            session.items,
            draft: session.draft,
            canvasSize: canvasSize,
            mosaicProvider: { [weak self] block in self?.mosaicImage(blockSize: block) },
            in: ctx
        )
        ctx.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        let pt = toCanvasPoint(viewPt)

        if session.tool == .text {
            if activeTextView != nil {
                commitActiveText()
            }
            beginTextInput(at: pt)
            return
        }

        if activeTextView != nil {
            commitActiveText()
        }
        window?.makeFirstResponder(self)

        dragStart = pt
        if session.tool == .freehand {
            freehandPoints = [pt]
            session.draft = .freehand(points: freehandPoints, color: session.color, lineWidth: session.stroke.lineWidth)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let pt = toCanvasPoint(convert(event.locationInWindow, from: nil))
        let shift = event.modifierFlags.contains(.shift)

        switch session.tool {
        case .rect:
            let rect = AnnotationGeometry.normalizedRect(from: start, to: pt, square: shift)
            session.draft = .rect(rect: rect, color: session.color, lineWidth: session.stroke.lineWidth)
        case .ellipse:
            let rect = AnnotationGeometry.normalizedRect(from: start, to: pt, square: shift)
            session.draft = .ellipse(rect: rect, color: session.color, lineWidth: session.stroke.lineWidth)
        case .arrow:
            let end = AnnotationGeometry.snappedEnd(from: start, to: pt, snap45: shift)
            session.draft = .arrow(start: start, end: end, color: session.color, lineWidth: session.stroke.lineWidth)
        case .freehand:
            if let last = freehandPoints.last, hypot(pt.x - last.x, pt.y - last.y) >= 1.5 {
                freehandPoints.append(pt)
                session.draft = .freehand(points: freehandPoints, color: session.color, lineWidth: session.stroke.lineWidth)
            }
        case .mosaic:
            let rect = AnnotationGeometry.normalizedRect(from: start, to: pt, square: shift)
            session.draft = .mosaic(rect: rect, blockSize: session.stroke.mosaicBlock)
        case .text:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            dragStart = nil
            freehandPoints = []
            session.draft = nil
            needsDisplay = true
        }
        guard let draft = session.draft else { return }
        switch draft {
        case .rect(_, let r, _, _), .ellipse(_, let r, _, _), .mosaic(_, let r, _):
            guard r.width >= 3 || r.height >= 3 else { return }
        case .arrow(_, let a, let b, _, _):
            guard hypot(b.x - a.x, b.y - a.y) >= 6 else { return }
        case .freehand(_, let pts, _, _):
            guard !pts.isEmpty else { return }
        case .text:
            break
        }
        session.append(draft)
    }

    private func beginTextInput(at canvasPt: CGPoint) {
        activeTextOrigin = canvasPt
        let s = displayScale
        let font = NSFont.systemFont(ofSize: session.stroke.fontSize * s, weight: .semibold)
        let initH = max(28, font.ascender - font.descender + 12)
        let x = min(canvasPt.x * s, max(4, bounds.width - 80))
        let y = min(canvasPt.y * s, max(4, bounds.height - initH - 4))
        // 补偿 NSTextView 的 inset(4,3) + lineFragmentPadding(2)，确保提交瞬间文字零偏移。
        activeTextOrigin = CGPoint(x: (x + 6) / s, y: (y + 3) / s)

        let tv = InlineAnnotationTextView(frame: NSRect(x: x, y: y, width: min(240, bounds.width - x - 4), height: initH))
        tv.delegate = self
        tv.font = font
        tv.textColor = session.color.nsColor
        tv.insertionPointColor = session.color.nsColor
        tv.drawsBackground = true
        tv.backgroundColor = NSColor.black.withAlphaComponent(0.32)
        tv.isRichText = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.textContainerInset = NSSize(width: 4, height: 3)
        tv.textContainer?.lineFragmentPadding = 2
        tv.wantsLayer = true
        tv.layer?.cornerRadius = 5
        tv.layer?.borderWidth = 1
        tv.layer?.borderColor = NSColor.white.withAlphaComponent(0.45).cgColor
        tv.onCommit = { [weak self] in self?.commitActiveText() }
        tv.onCancel = { [weak self] in self?.cancelActiveText() }

        addSubview(tv)
        activeTextView = tv
        window?.makeFirstResponder(tv)
    }

    func textDidChange(_ notification: Notification) {
        resizeActiveTextView()
    }

    private func resizeActiveTextView() {
        guard let tv = activeTextView,
              let tc = tv.textContainer,
              let lm = tv.layoutManager else { return }
        let maxW = max(80, bounds.width - tv.frame.minX - 6)
        tc.containerSize = NSSize(width: maxW - 8, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        let newW = min(maxW, max(120, ceil(used.width) + 26))
        let newH = min(bounds.height - tv.frame.minY - 4, max(28, ceil(used.height) + 12))
        tv.frame.size = NSSize(width: newW, height: newH)
    }
}

private struct CanvasRepresentable: NSViewRepresentable {
    let cgImage: CGImage
    let canvasSize: CGSize
    @ObservedObject var session: AnnotationSession
    let onCanvasReady: (AnnotationCanvasView) -> Void

    func makeNSView(context: Context) -> AnnotationCanvasView {
        let view = AnnotationCanvasView(cgImage: cgImage, canvasSize: canvasSize, session: session)
        DispatchQueue.main.async { onCanvasReady(view) }
        return view
    }

    func updateNSView(_ nsView: AnnotationCanvasView, context: Context) {
        if session.tool != .text && nsView.isEditingText {
            nsView.commitActiveText()
        } else {
            nsView.syncActiveTextStyle()
        }
        nsView.window?.invalidateCursorRects(for: nsView)
        nsView.needsDisplay = true
    }
}

// MARK: - SwiftUI 编辑器界面与工具栏

struct ScreenshotEditorView: View {
    let cgImage: CGImage
    let canvasSize: CGSize
    let displaySize: CGSize
    @ObservedObject var session: AnnotationSession
    let onCanvasReady: (AnnotationCanvasView) -> Void
    let onTranslate: () -> Void
    let onCancel: () -> Void
    let onSaveAs: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 顶部极简栏：显示像素尺寸、快捷键提示与关闭
            HStack(spacing: 10) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("截图标注")
                    .font(.system(size: 13, weight: .semibold))
                Text("\(cgImage.width) × \(cgImage.height)")
                    .font(.system(size: 11, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if displaySize.width < canvasSize.width - 1 {
                    let pct = Int((displaySize.width / canvasSize.width * 100).rounded())
                    Text("· \(pct)%")
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                if let msg = session.statusMessage {
                    let tint: Color = session.statusIsError ? .orange : .green
                    Text(msg)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(tint.opacity(0.15)))
                }
                Spacer()
                Text("1-6 工具 · T 翻译 · ⇧ 约束 · ⌘Z 撤销 · ↩ 完成复制 · Esc 取消")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Color.black.opacity(0.28))

            // 中间画布区域
            ZStack {
                Color(white: 0.10)
                CanvasRepresentable(
                    cgImage: cgImage,
                    canvasSize: canvasSize,
                    session: session,
                    onCanvasReady: onCanvasReady
                )
                .frame(width: displaySize.width, height: displaySize.height)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 14, x: 0, y: 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(14)

            // 底部工具栏
            toolbar
        }
        .background(Color(white: 0.11))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            // 工具选择
            HStack(spacing: 4) {
                ForEach(AnnotationTool.allCases) { tool in
                    Button {
                        session.tool = tool
                    } label: {
                        Image(systemName: tool.icon)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(session.tool == tool ? Color.accentColor : Color.white.opacity(0.06))
                            )
                            .foregroundStyle(session.tool == tool ? .white : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("\(tool.label)（按键 \(tool.shortcutHint)）")
                }
            }

            Divider().frame(height: 18)

            // 粗细 / 字号
            HStack(spacing: 4) {
                ForEach(StrokePreset.allCases) { preset in
                    Button {
                        session.stroke = preset
                    } label: {
                        Circle()
                            .fill(session.stroke == preset ? Color.white : Color.secondary)
                            .frame(width: preset.dotDiameter, height: preset.dotDiameter)
                            .frame(width: 24, height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(session.stroke == preset ? Color.white.opacity(0.16) : .clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("粗细：\(preset.label)")
                }
            }

            // 颜色（马赛克无需颜色但仍保留占位保持工具栏稳定）
            HStack(spacing: 6) {
                ForEach(AnnotationColor.presets) { c in
                    Button {
                        session.color = c
                    } label: {
                        Circle()
                            .fill(c.swiftUIColor)
                            .frame(width: 15, height: 15)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        session.color == c ? Color.white : Color.white.opacity(0.25),
                                        lineWidth: session.color == c ? 2.2 : 0.8
                                    )
                            )
                            .padding(2)
                    }
                    .buttonStyle(.plain)
                    .opacity(session.tool == .mosaic ? 0.35 : 1)
                    .disabled(session.tool == .mosaic)
                }
            }

            Divider().frame(height: 18)

            // 撤销 / 重做
            HStack(spacing: 4) {
                Button { session.undo() } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 26, height: 26)
                }
                .buttonStyle(EditorToolButtonStyle())
                .disabled(!session.canUndo)
                .help("撤销（⌘Z）")

                Button { session.redo() } label: {
                    Image(systemName: "arrow.uturn.forward").frame(width: 26, height: 26)
                }
                .buttonStyle(EditorToolButtonStyle())
                .disabled(!session.canRedo)
                .help("重做（⇧⌘Z）")
            }

            Divider().frame(height: 18)

            // OCR 翻译覆盖按钮（服务在线时可一键翻译/切换原译文，服务掉线时明确提示不可用）
            translateButton

            Spacer(minLength: 8)

            // 另存 / 取消 / 完成并复制
            Button { onSaveAs() } label: {
                Image(systemName: "square.and.arrow.down").frame(width: 28, height: 28)
            }
            .buttonStyle(EditorToolButtonStyle())
            .help("另存为 PNG（⌘S）")

            Button("取消") { onCancel() }
                .buttonStyle(EditorCapsuleButtonStyle(prominent: false))
                .help("取消（Esc）")

            Button {
                onDone()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                    Text("完成")
                }
            }
            .buttonStyle(EditorCapsuleButtonStyle(prominent: true))
            .help("完成并复制到剪贴板（↩ 或 ⌘C）")
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Color.black.opacity(0.32))
    }

    @ViewBuilder
    private var translateButton: some View {
        let state = session.translationService
        let disabled: Bool = {
            if session.isTranslating { return true }
            if session.hasTranslation { return false }
            return !state.isAvailable
        }()

        let title: String = {
            if session.isTranslating {
                if let p = session.translationProgress, !p.isEmpty { return "翻译 \(p)" }
                return "翻译中…"
            }
            if session.hasTranslation { return session.showTranslation ? "隐藏译文" : "显示译文" }
            switch state {
            case .checking: return "检测服务"
            case .available: return "翻译"
            case .unavailable: return "翻译不可用"
            }
        }()

        let helpText: String = {
            if session.isTranslating { return "正在 OCR 识别并调用本地模型翻译…" }
            if session.hasTranslation { return "切换显示译文/原文（快捷键 T）" }
            switch state {
            case .checking: return "正在检查翻译服务是否在线…"
            case .available(let model): return "OCR 识别并覆盖翻译（模型：\(model)，快捷键 T）"
            case .unavailable(let reason): return reason
            }
        }()

        let active = session.hasTranslation && session.showTranslation

        Button {
            onTranslate()
        } label: {
            HStack(spacing: 5) {
                if session.isTranslating {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 12, height: 12)
                } else {
                    Image(systemName: active ? "eye.slash" : "globe")
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(active ? Color.green.opacity(0.24) : Color.white.opacity(disabled ? 0.04 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(active ? Color.green.opacity(0.55) : .clear, lineWidth: 1)
            )
            .foregroundStyle(
                disabled ? Color.secondary.opacity(0.55) : (active ? Color.green : Color.white.opacity(0.92))
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
    }
}

private struct EditorToolButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isEnabled ? Color.white.opacity(configuration.isPressed ? 0.6 : 0.9) : Color.secondary.opacity(0.4))
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.08))
            )
    }
}

private struct EditorCapsuleButtonStyle: ButtonStyle {
    let prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.7 : 1))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(
                Capsule().fill(prominent
                    ? Color.accentColor.opacity(configuration.isPressed ? 0.75 : 1)
                    : Color.white.opacity(configuration.isPressed ? 0.20 : 0.10))
            )
    }
}

// MARK: - 编辑器窗口控制器

@MainActor
final class ScreenshotEditorController: NSObject, NSWindowDelegate {
    static let shared = ScreenshotEditorController()

    private var window: CardWindow?
    private var keyMonitor: Any?
    private var session: AnnotationSession?
    private var canvasView: AnnotationCanvasView?
    private var baseCGImage: CGImage?
    private var canvasSize: CGSize = .zero
    private var saveToFile = false
    private var saveFolder = ""
    private var onError: ((String) -> Void)?
    private var probeTask: Task<Void, Never>?
    private var prewarmOCRTask: Task<PreparedOCRResult?, Never>?
    private var translateTask: Task<Void, Never>?

    var isVisible: Bool { window?.isVisible == true }

    private override init() { super.init() }

    func closeIfOpen() {
        window?.close()
    }

    func present(
        pngData: Data,
        saveToFile: Bool,
        saveFolder: String,
        onError: ((String) -> Void)? = nil
    ) {
        guard let nsImage = NSImage(data: pngData),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            onError?("无法解码截图数据")
            NSSound.beep()
            return
        }
        let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
        let logicalSize: CGSize
        if nsImage.size.width > 0, nsImage.size.height > 0 {
            logicalSize = nsImage.size
        } else {
            logicalSize = CGSize(width: CGFloat(cgImage.width) / backingScale,
                                 height: CGFloat(cgImage.height) / backingScale)
        }
        present(cgImage: cgImage, canvasSize: logicalSize, saveToFile: saveToFile, saveFolder: saveFolder, onError: onError)
    }

    func present(
        cgImage: CGImage,
        canvasSize logicalSize: CGSize,
        saveToFile: Bool,
        saveFolder: String,
        onError: ((String) -> Void)? = nil
    ) {
        closeIfOpen()

        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let chromeW: CGFloat = 28
        let chromeH: CGFloat = 36 + 48 + 28
        let maxCanvasW = max(420, vf.width * 0.86 - chromeW)
        let maxCanvasH = max(260, vf.height * 0.84 - chromeH)
        let fitScale = min(1.0, min(maxCanvasW / max(logicalSize.width, 1), maxCanvasH / max(logicalSize.height, 1)))
        let displaySize = CGSize(
            width: (logicalSize.width * fitScale).rounded(),
            height: (logicalSize.height * fitScale).rounded()
        )

        let winW = max(820, displaySize.width + chromeW)
        let winH = max(300, displaySize.height + chromeH)

        let session = AnnotationSession()
        self.session = session
        self.baseCGImage = cgImage
        self.canvasSize = logicalSize
        self.saveToFile = saveToFile
        self.saveFolder = saveFolder
        self.onError = onError
        self.canvasView = nil

        let w = CardWindow(
            contentRect: NSRect(x: 0, y: 0, width: winW, height: winH),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.delegate = self
        w.title = "NotchDeck 截图标注"

        let root = ScreenshotEditorView(
            cgImage: cgImage,
            canvasSize: logicalSize,
            displaySize: displaySize,
            session: session,
            onCanvasReady: { [weak self, weak w] canvas in
                self?.canvasView = canvas
                w?.makeFirstResponder(canvas)
            },
            onTranslate: { [weak self] in self?.handleTranslateAction() },
            onCancel: { [weak self] in self?.window?.close() },
            onSaveAs: { [weak self] in self?.saveAsPNG() },
            onDone: { [weak self] in self?.completeAndCopy() }
        )
        w.contentView = NSHostingView(rootView: root)

        let origin = NSPoint(
            x: (vf.midX - winW / 2).rounded(),
            y: (vf.midY - winH / 2).rounded()
        )
        w.setFrameOrigin(origin)
        window = w

        installKeyMonitor()
        probeTranslationService()
        prewarmOCR()
        NSApp.setActivationPolicy(.regular)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func probeTranslationService() {
        probeTask?.cancel()
        guard let session else { return }
        session.translationService = .checking
        let config = AppSettings.shared.translationConfig
        probeTask = Task { @MainActor [weak self, weak session] in
            let state = await TranslationClient.checkAvailability(config: config)
            guard !Task.isCancelled, let self, let session, self.session === session else { return }
            session.translationService = state
        }
    }

    /// 打开截图编辑器时即在后台预热 Vision OCR + 合并 + 低分辨率色盘采样，点「翻译」时 OCR 阶段几乎 0ms。
    private func prewarmOCR() {
        prewarmOCRTask?.cancel()
        guard let cg = baseCGImage else { return }
        let config = AppSettings.shared.translationConfig
        guard config.engine == .fastOCR else {
            prewarmOCRTask = nil
            return
        }
        let size = canvasSize
        prewarmOCRTask = Task {
            try? await ScreenshotOCR.prepare(cgImage: cg, canvasSize: size, target: config.target)
        }
    }

    private func handleTranslateAction() {
        canvasView?.commitActiveText()
        guard let session, let baseCGImage else { return }
        guard !session.isTranslating else { return }
        // 已翻译过时直接切换原文/译文显示
        if session.hasTranslation {
            session.showTranslation.toggle()
            canvasView?.needsDisplay = true
            return
        }
        guard case .available(let activeModel) = session.translationService else { return }

        session.isTranslating = true
        session.translationProgress = nil
        let config = AppSettings.shared.translationConfig
        let size = canvasSize
        let startWall = CFAbsoluteTimeGetCurrent()

        translateTask?.cancel()
        translateTask = Task { @MainActor [weak self, weak session] in
            defer {
                if let session, self?.session === session {
                    session.isTranslating = false
                    session.translationProgress = nil
                }
            }
            do {
                guard let self, let session, self.session === session else { return }
                if config.engine == .aiVision {
                    try await self.runVLMTranslation(
                        cgImage: baseCGImage,
                        canvasSize: size,
                        model: activeModel,
                        config: config,
                        session: session,
                        startWall: startWall,
                        isFallback: false
                    )
                    return
                }

                // 1. 优先复用预热好的 OCR 结果，若尚未完成则等待其结束
                let prepared: PreparedOCRResult
                if let task = self.prewarmOCRTask, let ready = await task.value {
                    prepared = ready
                } else {
                    prepared = try await ScreenshotOCR.prepare(cgImage: baseCGImage, canvasSize: size, target: config.target)
                }
                guard !Task.isCancelled, self.session === session else { return }

                // 2. 本地整理：目标语言过滤 + 技术噪声剔除 + 去重 + 会话缓存命中分流
                let plan = TranslationOrganizer.buildPlan(from: prepared.blocks, target: config.target)

                if plan.candidateBlocks.isEmpty {
                    // Vision 1 个文本块都没扫出来（例如艺术字/低对比度图），自动回退 1-pass VLM 识图翻译
                    if prepared.blocks.isEmpty {
                        try await self.runVLMTranslation(
                            cgImage: baseCGImage,
                            canvasSize: size,
                            model: activeModel,
                            config: config,
                            session: session,
                            startWall: startWall,
                            isFallback: true
                        )
                    } else {
                        self.showTransientStatus("原文已是目标语言或无需翻译", isError: false)
                    }
                    return
                }

                // 3. 缓存命中的条目 0ms 立刻上屏
                if !plan.cachedOverlays.isEmpty {
                    session.translationOverlays = plan.cachedOverlays
                    session.showTranslation = true
                    self.canvasView?.needsDisplay = true
                }

                // 全部命中缓存，无需发 AI 请求
                if plan.uniqueTexts.isEmpty {
                    let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - startWall) * 1000).rounded())
                    self.showTransientStatus("已翻译 \(plan.cachedOverlays.count) 处（缓存 · \(elapsedMs)ms）", isError: false)
                    return
                }

                // 4. 单次 SSE 流式翻译：收到一行 `id\t译文` 立即覆盖渲染到画布
                let totalUnique = plan.uniqueTexts.count
                let progressBox = MainActorBox(0)
                session.translationProgress = "0/\(totalUnique)"

                _ = try await TranslationClient.translateStreaming(
                    texts: plan.uniqueTexts,
                    model: activeModel,
                    config: config
                ) { idx, translatedText in
                    guard idx >= 0, idx < plan.uniqueTexts.count else { return }
                    TranslationCache.shared.set(
                        target: config.target,
                        text: plan.uniqueTexts[idx],
                        translation: translatedText
                    )
                    let targetBlocks = plan.uniqueToBlocks[idx]
                    let newOverlays = targetBlocks.map { block in
                        TranslationOverlay(
                            rect: block.rect,
                            originalText: block.text,
                            translatedText: translatedText,
                            lineCount: block.lineCount,
                            backgroundColor: block.backgroundColor,
                            textColor: block.textColor
                        )
                    }
                    await MainActor.run { [weak self, weak session] in
                        guard let self, let session, self.session === session else { return }
                        session.translationOverlays.append(contentsOf: newOverlays)
                        session.showTranslation = true
                        progressBox.value += 1
                        session.translationProgress = "\(progressBox.value)/\(totalUnique)"
                        self.canvasView?.needsDisplay = true
                    }
                }

                guard !Task.isCancelled, self.session === session else { return }
                let changedCount = session.translationOverlays.filter {
                    $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        != $0.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
                }.count
                let elapsed = CFAbsoluteTimeGetCurrent() - startWall
                let timeStr = String(format: "%.2fs", elapsed)
                if changedCount > 0 {
                    let cacheNote = plan.cachedOverlays.isEmpty ? "" : "，缓存 \(plan.cachedOverlays.count)"
                    self.showTransientStatus("已翻译 \(changedCount) 处（\(timeStr)\(cacheNote)）", isError: false)
                } else {
                    self.showTransientStatus("原文已是目标语言（\(timeStr)）", isError: false)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, let session, self.session === session else { return }
                if case TranslationClient.ClientError.serviceUnavailable(let reason) = error {
                    session.translationService = .unavailable(reason: reason)
                } else if error is URLError {
                    session.translationService = .unavailable(reason: "服务已掉线")
                }
                self.showTransientStatus("翻译失败：\(error.localizedDescription)", isError: true)
                NSSound.beep()
            }
        }
    }

    private func runVLMTranslation(
        cgImage: CGImage,
        canvasSize: CGSize,
        model: String,
        config: TranslationConfig,
        session: AnnotationSession,
        startWall: CFAbsoluteTime,
        isFallback: Bool
    ) async throws {
        session.translationProgress = isFallback ? "视觉识别…" : "识图中…"
        let sampler = await Task.detached(priority: .userInitiated) {
            BitmapColorSampler(cgImage: cgImage, canvasSize: canvasSize)
        }.value
        let fallbackColors: (background: AnnotationColor, text: AnnotationColor) = (
            background: AnnotationColor(id: "bg", r: 0.12, g: 0.13, b: 0.16),
            text: AnnotationColor(id: "fg-light", r: 0.96, g: 0.97, b: 0.98)
        )
        let countBox = MainActorBox(0)

        let items = try await TranslationClient.translateImageWithVLM(
            cgImage: cgImage,
            model: model,
            config: config
        ) { vlmItem in
            let rect = CGRect(
                x: vlmItem.normalizedRect.minX * canvasSize.width,
                y: vlmItem.normalizedRect.minY * canvasSize.height,
                width: vlmItem.normalizedRect.width * canvasSize.width,
                height: vlmItem.normalizedRect.height * canvasSize.height
            )
            let colors = sampler?.sampleColors(for: rect) ?? fallbackColors
            let approxLines = max(1, Int((rect.height / 24).rounded()))
            let overlay = TranslationOverlay(
                rect: rect,
                originalText: vlmItem.originalText,
                translatedText: vlmItem.translatedText,
                lineCount: approxLines,
                backgroundColor: colors.background,
                textColor: colors.text
            )
            await MainActor.run { [weak self, weak session] in
                guard let self, let session, self.session === session else { return }
                session.translationOverlays.append(overlay)
                session.showTranslation = true
                countBox.value += 1
                session.translationProgress = "视觉 \(countBox.value)"
                self.canvasView?.needsDisplay = true
            }
        }

        guard !Task.isCancelled, self.session === session else { return }
        let timeStr = String(format: "%.2fs", CFAbsoluteTimeGetCurrent() - startWall)
        if items.isEmpty {
            showTransientStatus("未识别到可翻译文字（\(timeStr)）", isError: true)
        } else {
            let tag = isFallback ? "视觉兜底" : "AI视觉"
            showTransientStatus("\(tag)已翻译 \(items.count) 处（\(timeStr)）", isError: false)
        }
    }

    private func showTransientStatus(_ text: String, isError: Bool) {
        session?.statusIsError = isError
        session?.statusMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.session?.statusMessage == text {
                self?.session?.statusMessage = nil
                self?.session?.statusIsError = false
            }
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let w = self.window, event.window === w else { return event }
            return self.handleKeyDown(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let session else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // 文本输入中仅放行由 InlineAnnotationTextView 自己处理（支持中文 IME）。
        if canvasView?.isEditingText == true {
            if flags.contains(.command), event.keyCode == 36 || event.keyCode == 76 {
                canvasView?.commitActiveText()
                return true
            }
            return false
        }

        if event.keyCode == 53 { // Esc
            window?.close()
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            completeAndCopy()
            return true
        }
        if flags == .command, let ch = event.charactersIgnoringModifiers?.lowercased() {
            switch ch {
            case "z":
                session.undo()
                return true
            case "c":
                completeAndCopy()
                return true
            case "s":
                saveAsPNG()
                return true
            case "w":
                window?.close()
                return true
            default:
                break
            }
        }
        if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
            session.redo()
            return true
        }
        if flags.isEmpty, let ch = event.charactersIgnoringModifiers?.lowercased() {
            if ch == "t" {
                handleTranslateAction()
                return true
            }
            if let num = Int(ch), let tool = AnnotationTool(rawValue: num) {
                session.tool = tool
                return true
            }
        }
        return false
    }

    private func renderCurrentPNG() -> Data? {
        canvasView?.commitActiveText()
        guard let baseCGImage, let session else { return nil }
        return ScreenshotRenderer.renderPNG(
            baseImage: baseCGImage,
            canvasSize: canvasSize,
            items: session.items,
            translationOverlays: session.showTranslation ? session.translationOverlays : []
        )
    }

    private func completeAndCopy() {
        guard let data = renderCurrentPNG() else {
            onError?("合成标注截图失败")
            NSSound.beep()
            return
        }
        ScreenshotManager.copyPNGToPasteboard(data)
        if saveToFile {
            do {
                try ScreenshotManager.savePNG(data, into: saveFolder)
            } catch {
                onError?("保存截图失败：\(error.localizedDescription)")
                NSSound.beep()
            }
        }
        window?.close()
    }

    private func saveAsPNG() {
        guard let data = renderCurrentPNG() else {
            NSSound.beep()
            return
        }
        let panel = NSSavePanel()
        panel.title = "保存截图"
        panel.allowedContentTypes = [.png]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "NotchDeck-\(df.string(from: Date())).png"
        let expanded = (saveFolder as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            session?.statusMessage = "已保存"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                if self?.session?.statusMessage == "已保存" {
                    self?.session?.statusMessage = nil
                }
            }
        } catch {
            onError?("保存截图失败：\(error.localizedDescription)")
            NSSound.beep()
        }
    }

    func windowWillClose(_ notification: Notification) {
        probeTask?.cancel(); probeTask = nil
        prewarmOCRTask?.cancel(); prewarmOCRTask = nil
        translateTask?.cancel(); translateTask = nil
        removeKeyMonitor()
        window?.delegate = nil
        canvasView = nil
        session = nil
        baseCGImage = nil
        window = nil
        // 若主界面窗口未打开，切回仅灵动岛模式（不常驻 Dock）。
        let hasMainCard = NSApp.windows.contains { $0 is CardWindow && $0.isVisible && $0.title == "NotchDeck" }
        if !hasMainCard {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

@MainActor
private final class MainActorBox<T> {
    var value: T
    init(_ value: T) { self.value = value }
}
