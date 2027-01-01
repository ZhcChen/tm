import AppKit
import CoreGraphics
import Foundation

// 生成 NotchDeck 的 1024x1024 原生矢量级 macOS 图标与 .iconset PNG 集合。
// 用法：swift scripts/make-icon.swift assets/AppIcon-1024.png assets/AppIcon.iconset

guard CommandLine.arguments.count >= 3 else {
    fputs("用法：swift scripts/make-icon.swift <输出1024.png> <输出目录.iconset>\n", stderr)
    exit(1)
}

let out1024 = URL(fileURLWithPath: CommandLine.arguments[1])
let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, alpha])!
}

/// 连续曲率圆角矩形（逼近 macOS Big Sur / macOS 26 squircle）。
func squirclePath(in rect: CGRect, radius r: CGFloat) -> CGPath {
    NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).cgPathCompat
}

extension NSBezierPath {
    var cgPathCompat: CGPath {
        let path = CGMutablePath()
        var points = [CGPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &points) {
            case .moveTo: path.move(to: points[0])
            case .lineTo: path.addLine(to: points[0])
            case .curveTo, .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
    }
}

func makeIcon(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let s = CGFloat(size) / 1024.0
    ctx.scaleBy(x: s, y: s)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS 图标网格：824x824 主体居中（每侧留 100px 投影安全区）
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyRadius: CGFloat = 186
    let bodyPath = squirclePath(in: body, radius: bodyRadius)
    let cs = CGColorSpaceCreateDeviceRGB()

    // 1. 柔和外投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: color(0x000000, alpha: 0.45))
    ctx.addPath(bodyPath)
    ctx.setFillColor(color(0x0D0F14))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. 裁剪进黑曜石主体
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()

    // 深邃黑曜石纵向渐变
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(0x282D38), color(0x161920), color(0x0B0D12)] as CFArray,
        locations: [0.0, 0.48, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )

    // 顶部极淡冷光环境晕（增加层次，不花哨）
    let ambient = CGGradient(
        colorsSpace: cs,
        colors: [color(0x6D88C5, alpha: 0.16), color(0x6D88C5, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        ambient,
        startCenter: CGPoint(x: 512, y: 840),
        startRadius: 10,
        endCenter: CGPoint(x: 512, y: 760),
        endRadius: 520,
        options: []
    )

    // 底部极淡暖色/青色微光，呼应四色状态点
    let bottomTint = CGGradient(
        colorsSpace: cs,
        colors: [color(0x59B8FF, alpha: 0.08), color(0x000000, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        bottomTint,
        startCenter: CGPoint(x: 640, y: 220),
        startRadius: 10,
        endCenter: CGPoint(x: 640, y: 220),
        endRadius: 380,
        options: []
    )

    // 3. 顶部嵌入式「灵动岛」药丸 + 四色发光状态光点（CoreGraphics 原点在左下角）
    let notchRect = CGRect(x: 276, y: 748, width: 472, height: 192)
    let notchPath = squirclePath(in: notchRect, radius: 70)

    // 药丸软投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: color(0x000000, alpha: 0.65))
    ctx.addPath(notchPath)
    ctx.setFillColor(color(0x030406))
    ctx.fillPath()
    ctx.restoreGState()

    // 药丸细微玻璃边框（下缘最明显）
    ctx.saveGState()
    ctx.addPath(notchPath)
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.13))
    ctx.setLineWidth(2.5)
    ctx.strokePath()
    ctx.restoreGState()

    // 药丸内轻微的顶部高光条（模拟屏幕边框衔接）
    ctx.saveGState()
    ctx.addPath(notchPath)
    ctx.clip()
    let pillSheen = CGGradient(
        colorsSpace: cs,
        colors: [color(0xFFFFFF, alpha: 0.07), color(0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        pillSheen,
        start: CGPoint(x: 512, y: 752),
        end: CGPoint(x: 512, y: 840),
        options: []
    )
    ctx.restoreGState()

    // 四颗状态光点：玫红（等你）、橙（运行）、浅蓝（后台）、绿（完成）
    let orbs: [(cx: CGFloat, hex: UInt32, topHex: UInt32)] = [
        (377, 0xFF4578, 0xFFA5BE),
        (467, 0xFF9F0A, 0xFFD98A),
        (557, 0x4FC3FF, 0xBAE8FF),
        (647, 0x30D158, 0xA8F5BC),
    ]
    let orbY: CGFloat = 824
    let orbR: CGFloat = 27

    for orb in orbs {
        let center = CGPoint(x: orb.cx, y: orbY)
        // 外晕发光
        let glow = CGGradient(
            colorsSpace: cs,
            colors: [color(orb.hex, alpha: 0.58), color(orb.hex, alpha: 0.14), color(orb.hex, alpha: 0.0)] as CFArray,
            locations: [0.0, 0.45, 1.0]
        )!
        ctx.drawRadialGradient(
            glow,
            startCenter: center,
            startRadius: orbR * 0.4,
            endCenter: center,
            endRadius: orbR * 2.55,
            options: []
        )

        // 球体填充
        let sphereRect = CGRect(x: orb.cx - orbR, y: orbY - orbR, width: orbR * 2, height: orbR * 2)
        ctx.saveGState()
        ctx.addEllipse(in: sphereRect)
        ctx.clip()
        let sphereGrad = CGGradient(
            colorsSpace: cs,
            colors: [color(orb.topHex), color(orb.hex)] as CFArray,
            locations: [0.0, 0.72]
        )!
        ctx.drawRadialGradient(
            sphereGrad,
            startCenter: CGPoint(x: orb.cx - 7, y: orbY + 10),
            startRadius: 0,
            endCenter: center,
            endRadius: orbR * 1.15,
            options: [.drawsAfterEndLocation]
        )
        // 柔和玻璃反光
        let spec = CGGradient(
            colorsSpace: cs,
            colors: [color(0xFFFFFF, alpha: 0.62), color(0xFFFFFF, alpha: 0.0)] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawRadialGradient(
            spec,
            startCenter: CGPoint(x: orb.cx - 8, y: orbY + 11),
            startRadius: 0,
            endCenter: CGPoint(x: orb.cx - 8, y: orbY + 11),
            endRadius: orbR * 0.68,
            options: []
        )
        ctx.restoreGState()
    }

    // 4. 下方「Deck」极简暗玻璃控制台卡片
    let deckRect = CGRect(x: 194, y: 212, width: 636, height: 470)
    let deckPath = squirclePath(in: deckRect, radius: 66)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: color(0x000000, alpha: 0.50))
    ctx.addPath(deckPath)
    ctx.setFillColor(color(0x10131A, alpha: 0.88))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(deckPath)
    ctx.clip()
    let deckGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(0x202632, alpha: 0.72), color(0x12161E, alpha: 0.90)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        deckGrad,
        start: CGPoint(x: 512, y: 682),
        end: CGPoint(x: 512, y: 212),
        options: []
    )
    ctx.restoreGState()

    // Deck 玻璃内描边
    ctx.saveGState()
    ctx.addPath(deckPath)
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.11))
    ctx.setLineWidth(2.5)
    ctx.strokePath()
    ctx.restoreGState()

    // 三条极简会话条（与顶部状态点呼应，无文字）
    let rows: [(y: CGFloat, dotHex: UInt32, barW: CGFloat, rightW: CGFloat, highlight: Bool)] = [
        (540, 0xFF4578, 250, 96, true),
        (406, 0xFF9F0A, 310, 74, false),
        (272, 0x4FC3FF, 200, 118, false),
    ]
    for row in rows {
        let rowRect = CGRect(x: 242, y: row.y, width: 540, height: 94)
        let rowPath = squirclePath(in: rowRect, radius: 28)
        ctx.saveGState()
        ctx.addPath(rowPath)
        ctx.setFillColor(color(0xFFFFFF, alpha: row.highlight ? 0.085 : 0.045))
        ctx.fillPath()
        ctx.addPath(rowPath)
        ctx.setStrokeColor(color(row.highlight ? row.dotHex : 0xFFFFFF, alpha: row.highlight ? 0.36 : 0.06))
        ctx.setLineWidth(2)
        ctx.strokePath()
        ctx.restoreGState()

        // 左侧小发光圆点
        let dCenter = CGPoint(x: 294, y: row.y + 47)
        let dGlow = CGGradient(
            colorsSpace: cs,
            colors: [color(row.dotHex, alpha: 0.45), color(row.dotHex, alpha: 0.0)] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawRadialGradient(dGlow, startCenter: dCenter, startRadius: 6, endCenter: dCenter, endRadius: 34, options: [])
        ctx.setFillColor(color(row.dotHex))
        ctx.fillEllipse(in: CGRect(x: dCenter.x - 14, y: dCenter.y - 14, width: 28, height: 28))

        // 占位主条
        let barRect = CGRect(x: 336, y: row.y + 35, width: row.barW, height: 24)
        ctx.addPath(squirclePath(in: barRect, radius: 12))
        ctx.setFillColor(color(0xFFFFFF, alpha: row.highlight ? 0.30 : 0.20))
        ctx.fillPath()

        // 右侧短状态胶囊（保持色彩清透不发灰）
        let rRect = CGRect(x: 744 - row.rightW, y: row.y + 37, width: row.rightW, height: 20)
        ctx.addPath(squirclePath(in: rRect, radius: 10))
        ctx.setFillColor(color(row.dotHex, alpha: row.highlight ? 0.90 : 0.78))
        ctx.fillPath()
    }

    // 主体 1px 内高光环（提升黑底质感）
    ctx.restoreGState() // 退出 clip
    ctx.saveGState()
    ctx.addPath(squirclePath(in: body.insetBy(dx: 1.5, dy: 1.5), radius: bodyRadius - 1.5))
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.16))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.restoreGState()

    return rep
}

func savePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-icon", code: 1)
    }
    try data.write(to: url, options: .atomic)
}

func resize(_ source: NSBitmapImageRep, pixels: Int) -> NSBitmapImageRep {
    let target = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    target.size = NSSize(width: pixels, height: pixels)
    let ctx = NSGraphicsContext(bitmapImageRep: target)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    let img = NSImage(size: NSSize(width: source.pixelsWide, height: source.pixelsHigh))
    img.addRepresentation(source)
    img.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
             from: NSRect(x: 0, y: 0, width: source.pixelsWide, height: source.pixelsHigh),
             operation: .copy, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()
    return target
}

let fm = FileManager.default
try fm.createDirectory(at: out1024.deletingLastPathComponent(), withIntermediateDirectories: true)
try? fm.removeItem(at: iconsetDir)
try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let master = makeIcon(size: 1024)
try savePNG(master, to: out1024)

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]
for (name, px) in entries {
    let rep = px == 1024 ? master : resize(master, pixels: px)
    try savePNG(rep, to: iconsetDir.appendingPathComponent(name))
}
print("generated \(out1024.path) and \(iconsetDir.path)")
