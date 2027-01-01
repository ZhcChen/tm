import AppKit
import CoreText
import Foundation
import Vision

/// 截图翻译目标语言。
enum TranslationTarget: String, CaseIterable, Identifiable, Sendable {
    case zhCN = "zh-CN"
    case autoZhEn = "auto-zh-en"
    case en = "en"
    case ja = "ja"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .zhCN: return "简体中文（默认）"
        case .autoZhEn: return "自动中英互译"
        case .en: return "English"
        case .ja: return "日本語"
        }
    }

    var instruction: String {
        switch self {
        case .zhCN:
            return "Translate every item into concise, natural Simplified Chinese. If an item is already Simplified Chinese, keep it unchanged."
        case .autoZhEn:
            return "If an item is primarily Chinese, translate it into concise natural English; otherwise translate it into concise natural Simplified Chinese."
        case .en:
            return "Translate every item into concise, natural English. If an item is already English, keep it unchanged."
        case .ja:
            return "Translate every item into concise, natural Japanese. If an item is already Japanese, keep it unchanged."
        }
    }

    var vlmSkipRule: String {
        switch self {
        case .zhCN: return "Skip text that is already Simplified Chinese, pure numbers, URLs, or file paths."
        case .autoZhEn: return "Skip pure numbers, timestamps, URLs, or file paths."
        case .en: return "Skip text that is already English, pure numbers, URLs, or file paths."
        case .ja: return "Skip text that is already Japanese, pure numbers, URLs, or file paths."
        }
    }
}

/// 截图翻译识别引擎模式。
enum TranslationEngineMode: String, CaseIterable, Identifiable, Sendable {
    case fastOCR = "fast-ocr"
    case aiVision = "ai-vision"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fastOCR: return "极速 OCR + 流式翻译（默认）"
        case .aiVision: return "AI 视觉整图（VLM 直出）"
        }
    }
}

/// 翻译服务在线状态。
enum TranslationServiceState: Equatable, Sendable {
    case checking
    case available(model: String)
    case unavailable(reason: String)

    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }
}

/// OCR 识别出的原始文字块（左上角原点，画布逻辑点坐标）。
struct OCRTextBlock: Equatable, Sendable {
    var rect: CGRect
    var text: String
    var lineCount: Int = 1
}

/// 预热阶段生成的 OCR 块（已合并同行/段落并预先采样底色与文字色）。
struct PreparedOCRBlock: Equatable, Sendable {
    let rect: CGRect
    let text: String
    let lineCount: Int
    let backgroundColor: AnnotationColor
    let textColor: AnnotationColor
}

/// 覆盖在截图原文字位置上的译文图层项。
struct TranslationOverlay: Equatable, Identifiable, Sendable {
    let id: UUID
    let rect: CGRect
    let originalText: String
    let translatedText: String
    let lineCount: Int
    let backgroundColor: AnnotationColor
    let textColor: AnnotationColor

    init(
        id: UUID = UUID(),
        rect: CGRect,
        originalText: String,
        translatedText: String,
        lineCount: Int,
        backgroundColor: AnnotationColor,
        textColor: AnnotationColor
    ) {
        self.id = id
        self.rect = rect
        self.originalText = originalText
        self.translatedText = translatedText
        self.lineCount = lineCount
        self.backgroundColor = backgroundColor
        self.textColor = textColor
    }
}

/// 一次 OCR 预处理的完整产出（包含预采样色盘和计时）。
struct PreparedOCRResult: Sendable {
    let blocks: [PreparedOCRBlock]
    let sampler: BitmapColorSampler?
    let rawObservationCount: Int
    let ocrMs: Int
    let postProcessMs: Int
}

/// 整理后的翻译计划（区分缓存直接命中与需要发给 AI 的唯一文本）。
struct TranslationPlan: Sendable {
    let candidateBlocks: [PreparedOCRBlock]
    /// 已在本地会话缓存命中的覆盖项（0ms 即可渲染）。
    let cachedOverlays: [TranslationOverlay]
    /// 需要发送给 AI 的去重唯一原文列表（按视觉阅读顺序排列）。
    let uniqueTexts: [String]
    /// `uniqueTexts[i]` 对应的原画布块索引列表（支持同文案一译多贴）。
    let uniqueToBlocks: [[PreparedOCRBlock]]
    let skippedCount: Int
    let dedupSavedCount: Int
}

/// 翻译性能耗时统计。
struct TranslationMetrics: Sendable {
    let rawOCRCount: Int
    let mergedCount: Int
    let filteredCount: Int
    let uniqueAICount: Int
    let cacheHitCount: Int
    let ocrMs: Int
    let organizeMs: Int
    let firstOverlayMs: Int
    let aiTotalMs: Int
    let totalMs: Int
    let usedVLM: Bool
}

// MARK: - 共享低分辨率底色采样器（单次缩图，百框采样 < 2ms）

struct BitmapColorSampler: Sendable {
    private let width: Int
    private let height: Int
    private let bytesPerRow: Int
    private let bytes: [UInt8]
    private let canvasSize: CGSize

    init?(cgImage: CGImage, canvasSize: CGSize, maxDimension: Int = 800) {
        let pxW = cgImage.width
        let pxH = cgImage.height
        guard pxW > 0, pxH > 0, canvasSize.width > 0, canvasSize.height > 0 else { return nil }

        let scale = min(1.0, Double(maxDimension) / Double(max(pxW, pxH)))
        let w = max(2, Int((Double(pxW) * scale).rounded()))
        let h = max(2, Int((Double(pxH) * scale).rounded()))
        let bpr = w * 4
        var buf = [UInt8](repeating: 0, count: h * bpr)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        self.width = w
        self.height = h
        self.bytesPerRow = bpr
        self.bytes = buf
        self.canvasSize = canvasSize
    }

    func sampleColors(for rect: CGRect) -> (background: AnnotationColor, text: AnnotationColor) {
        let fallbackBg = AnnotationColor(id: "bg", r: 0.12, g: 0.13, b: 0.16)
        let lightText = AnnotationColor(id: "fg-light", r: 0.96, g: 0.97, b: 0.98)
        let darkText = AnnotationColor(id: "fg-dark", r: 0.08, g: 0.09, b: 0.11)

        let scaleX = CGFloat(width) / canvasSize.width
        let scaleY = CGFloat(height) / canvasSize.height
        let pad = max(2, Int((3 * max(scaleX, scaleY)).rounded()))

        let minX = max(0, Int((rect.minX * scaleX).rounded(.down)) - pad)
        let minY = max(0, Int((rect.minY * scaleY).rounded(.down)) - pad)
        let maxX = min(width - 1, Int((rect.maxX * scaleX).rounded(.up)) + pad)
        let maxY = min(height - 1, Int((rect.maxY * scaleY).rounded(.up)) + pad)
        guard maxX > minX, maxY > minY else { return (fallbackBg, lightText) }

        var rs: [UInt8] = []
        var gs: [UInt8] = []
        var bs: [UInt8] = []
        rs.reserveCapacity(36)
        gs.reserveCapacity(36)
        bs.reserveCapacity(36)

        func pick(_ x: Int, _ y: Int) {
            let cx = max(0, min(width - 1, x))
            let cy = max(0, min(height - 1, y))
            let off = cy * bytesPerRow + cx * 4
            rs.append(bytes[off])
            gs.append(bytes[off + 1])
            bs.append(bytes[off + 2])
        }

        let steps = 8
        let spanX = maxX - minX
        let spanY = maxY - minY
        for i in 0...steps {
            let x = minX + spanX * i / steps
            pick(x, minY)
            pick(x, maxY)
            let y = minY + spanY * i / steps
            pick(minX, y)
            pick(maxX, y)
        }

        guard !rs.isEmpty else { return (fallbackBg, lightText) }
        rs.sort(); gs.sort(); bs.sort()
        let mid = rs.count / 2
        let r = CGFloat(rs[mid]) / 255.0
        let g = CGFloat(gs[mid]) / 255.0
        let b = CGFloat(bs[mid]) / 255.0
        let bg = AnnotationColor(id: "sampled-bg", r: r, g: g, b: b)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return (bg, luminance >= 0.52 ? darkText : lightText)
    }
}

// MARK: - 会话级 LRU 译文缓存（跨截图 0ms 秒出常见 UI 词条）

final class TranslationCache: @unchecked Sendable {
    static let shared = TranslationCache()

    private let lock = NSLock()
    private var storage: [String: String] = [:]
    private var order: [String] = []
    private let capacity = 1200

    private static func key(target: TranslationTarget, text: String) -> String {
        "\(target.rawValue)\u{1F}\(text)"
    }

    func get(target: TranslationTarget, text: String) -> String? {
        let k = Self.key(target: target, text: text)
        lock.lock()
        defer { lock.unlock() }
        return storage[k]
    }

    func set(target: TranslationTarget, text: String, translation: String) {
        let trimmed = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let k = Self.key(target: target, text: text)
        lock.lock()
        defer { lock.unlock() }
        if storage[k] == nil {
            order.append(k)
            if order.count > capacity, let oldest = order.first {
                order.removeFirst()
                storage.removeValue(forKey: oldest)
            }
        }
        storage[k] = trimmed
    }

    func clear() {
        lock.lock()
        storage.removeAll()
        order.removeAll()
        lock.unlock()
    }
}

// MARK: - 原生 Vision OCR + 同行/段落合并 + 目标语言/噪声过滤

enum ScreenshotOCR {
    /// 根据目标语言挑选精简且高精度的 Vision 识别语言集。
    /// 注意：必须把 `zh-Hans`（或 `ja-JP`）放在首位，否则 Vision 会选纯拉丁模型导致中文被乱码化。
    static func recognitionLanguages(for target: TranslationTarget) -> [String] {
        switch target {
        case .zhCN: return ["zh-Hans", "en-US", "ja-JP"]
        case .autoZhEn: return ["zh-Hans", "en-US"]
        case .en: return ["zh-Hans", "en-US", "ja-JP"]
        case .ja: return ["ja-JP", "zh-Hans", "en-US"]
        }
    }

    private static let warmupLock = NSLock()
    private static var warmupStarted = false

    /// 应用启动后静默预热 Vision OCR（首次冷启动加载/编译模型可能耗时 ~25s，预热后稳定在 ~150-250ms）。
    static func warmUpInBackground(target: TranslationTarget) {
        warmupLock.lock()
        if warmupStarted {
            warmupLock.unlock()
            return
        }
        warmupStarted = true
        warmupLock.unlock()

        Task.detached(priority: .background) {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let w = 160, h = 40
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.setFillColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let font = CTFontCreateWithName("HelveticaNeue" as CFString, 18, nil)
            let attr = CFAttributedStringCreate(nil, "Warmup 预热" as CFString, [
                kCTFontAttributeName: font,
                kCTForegroundColorAttributeName: CGColor(red: 1, green: 1, blue: 1, alpha: 1),
            ] as CFDictionary)!
            let line = CTLineCreateWithAttributedString(attr)
            ctx.textPosition = CGPoint(x: 10, y: 12)
            CTLineDraw(line, ctx)
            guard let cg = ctx.makeImage() else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.automaticallyDetectsLanguage = false
            req.recognitionLanguages = recognitionLanguages(for: target)
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        }
    }

    /// 完整后台预处理：Vision OCR + 同行合并 + 段落合并 + 共享低分辨率底色采样。
    /// 可在打开截图编辑器时立即预热，用户点击「翻译」时 OCR 阶段几乎 0ms。
    static func prepare(
        cgImage: CGImage,
        canvasSize: CGSize,
        target: TranslationTarget
    ) async throws -> PreparedOCRResult {
        let task = Task.detached(priority: .userInitiated) { () throws -> PreparedOCRResult in
            let t0 = CFAbsoluteTimeGetCurrent()
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = false
            request.recognitionLanguages = recognitionLanguages(for: target)

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            let t1 = CFAbsoluteTimeGetCurrent()

            let observations = request.results ?? []
            let rawBlocks: [OCRTextBlock] = observations.compactMap { obs in
                guard let candidate = obs.topCandidates(1).first else { return nil }
                let str = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !str.isEmpty else { return nil }
                let box = obs.boundingBox
                let rect = CGRect(
                    x: box.minX * canvasSize.width,
                    y: (1.0 - box.maxY) * canvasSize.height,
                    width: box.width * canvasSize.width,
                    height: box.height * canvasSize.height
                )
                guard rect.width >= 4, rect.height >= 4 else { return nil }
                return OCRTextBlock(rect: rect, text: str, lineCount: 1)
            }

            let merged = mergeParagraphs(mergeSameLine(rawBlocks))
            let sampler = BitmapColorSampler(cgImage: cgImage, canvasSize: canvasSize)
            let fallbackColors: (background: AnnotationColor, text: AnnotationColor) = (
                background: AnnotationColor(id: "bg", r: 0.12, g: 0.13, b: 0.16),
                text: AnnotationColor(id: "fg-light", r: 0.96, g: 0.97, b: 0.98)
            )

            let prepared: [PreparedOCRBlock] = merged.map { b in
                let colors = sampler?.sampleColors(for: b.rect) ?? fallbackColors
                return PreparedOCRBlock(
                    rect: b.rect,
                    text: b.text,
                    lineCount: b.lineCount,
                    backgroundColor: colors.background,
                    textColor: colors.text
                )
            }
            let t2 = CFAbsoluteTimeGetCurrent()

            return PreparedOCRResult(
                blocks: prepared,
                sampler: sampler,
                rawObservationCount: observations.count,
                ocrMs: Int(((t1 - t0) * 1000).rounded()),
                postProcessMs: Int(((t2 - t1) * 1000).rounded())
            )
        }
        return try await task.value
    }

    /// 兼容旧调用的简化 OCR 接口。
    static func recognize(cgImage: CGImage, canvasSize: CGSize) async throws -> [OCRTextBlock] {
        let prepared = try await prepare(cgImage: cgImage, canvasSize: canvasSize, target: .zhCN)
        return prepared.blocks
            .filter { shouldTranslate($0.text) }
            .map { OCRTextBlock(rect: $0.rect, text: $0.text, lineCount: $0.lineCount) }
    }

    /// 兼容旧调用的单框采样接口。
    static func sampleColors(
        cgImage: CGImage,
        canvasSize: CGSize,
        rect: CGRect
    ) -> (background: AnnotationColor, text: AnnotationColor) {
        if let sampler = BitmapColorSampler(cgImage: cgImage, canvasSize: canvasSize) {
            return sampler.sampleColors(for: rect)
        }
        return (
            AnnotationColor(id: "bg", r: 0.12, g: 0.13, b: 0.16),
            AnnotationColor(id: "fg-light", r: 0.96, g: 0.97, b: 0.98)
        )
    }

    // MARK: - 文本清洗与目标语言智能过滤

    /// 通用噪声过滤（不区分目标语言，用于兼容及基础过滤）。
    static func shouldTranslate(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 || trimmed.unicodeScalars.contains(where: isCJK) else { return false }
        guard trimmed.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else { return false }
        return !isTechnicalNoise(trimmed)
    }

    /// 目标语言感知过滤：跳过已经是目标语言的文本、路径/URL/命令/代码标识符/纯数字等无效项。
    static func needsTranslation(_ text: String, target: TranslationTarget) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard shouldTranslate(trimmed) else { return false }

        let stats = scriptStats(trimmed)
        switch target {
        case .zhCN:
            // 没有任何非中文文字（拉丁/日文假名/韩文/西里尔等）→ 本身已是中文，直接跳过
            if stats.latin == 0 && stats.kana == 0 && stats.hangul == 0 && stats.otherLetters == 0 {
                return false
            }
            // 中英混排短句（如 "已安装并重启 NotchDeck" / "设置 → 截图翻译（OCR + 模型服务）"）
            if stats.han >= 2 && stats.kana == 0 && stats.hangul == 0 && stats.otherLetters == 0 {
                // 仅当包含连续 >= 3 个英文单词，或英文比重明显高于中文时才翻译
                if stats.maxConsecutiveLatinWords < 3 && stats.latin < stats.han * 3 {
                    return false
                }
            }
            // 单个纯英文短词如果是缩写/品牌/代码标识符（如 OK, API, macOS, handleClick）则跳过
            if stats.han == 0 && stats.kana == 0 && stats.hangul == 0 && !trimmed.contains(" ") {
                if isUntranslatableSingleToken(trimmed) { return false }
            }
            return true

        case .en:
            // 已经是纯拉丁/ASCII 英文，无需再翻成英文
            if stats.han == 0 && stats.kana == 0 && stats.hangul == 0 && stats.otherLetters == 0 {
                return false
            }
            return true

        case .ja:
            // 已有明显假名且无成句外语，视为已是日语
            if stats.kana >= 2 && stats.maxConsecutiveLatinWords < 3 && stats.hangul == 0 {
                return false
            }
            if stats.han == 0 && stats.kana == 0 && stats.hangul == 0 && !trimmed.contains(" ") {
                if isUntranslatableSingleToken(trimmed) { return false }
            }
            return true

        case .autoZhEn:
            if stats.han == 0 && stats.kana == 0 && stats.hangul == 0 && !trimmed.contains(" ") {
                if isUntranslatableSingleToken(trimmed) { return false }
            }
            return true
        }
    }

    private struct ScriptStats {
        var han = 0
        var kana = 0
        var hangul = 0
        var latin = 0
        var otherLetters = 0
        var maxConsecutiveLatinWords = 0
    }

    private static func scriptStats(_ text: String) -> ScriptStats {
        var s = ScriptStats()
        for scalar in text.unicodeScalars {
            if isHan(scalar) { s.han += 1 }
            else if isKana(scalar) { s.kana += 1 }
            else if isHangul(scalar) { s.hangul += 1 }
            else if isASCIIAlpha(scalar) || (0x00C0...0x024F).contains(scalar.value) { s.latin += 1 }
            else if CharacterSet.letters.contains(scalar) { s.otherLetters += 1 }
        }
        // 统计连续普通英文单词数量（用于识别中英混排里的英文整句 vs 夹杂的产品名）
        var run = 0
        for rawToken in text.split(whereSeparator: { $0.isWhitespace }) {
            let token = rawToken.trimmingCharacters(in: CharacterSet.punctuationCharacters)
            let isWord = token.count >= 2 && token.unicodeScalars.allSatisfy { isASCIIAlpha($0) || $0 == "'" || $0 == "-" }
            if isWord {
                run += 1
                if run > s.maxConsecutiveLatinWords { s.maxConsecutiveLatinWords = run }
            } else {
                run = 0
            }
        }
        return s
    }

    /// 识别不应发给翻译模型的路径、URL、命令行、哈希、尺寸、版本号等技术噪声。
    private static func isTechnicalNoise(_ text: String) -> Bool {
        let lower = text.lowercased()
        // 1. URL / 协议前缀
        if lower.hasPrefix("http://") || lower.hasPrefix("https://")
            || lower.hasPrefix("file://") || lower.hasPrefix("ws://")
            || lower.hasPrefix("wss://") || lower.hasPrefix("ssh://")
            || lower.hasPrefix("localhost:") {
            return true
        }
        // 2. Unix 绝对/相对路径（不含空格或首段即路径且无中文）
        if (text.hasPrefix("/") || text.hasPrefix("~/") || text.hasPrefix("./") || text.hasPrefix("../"))
            && !text.contains(" ") {
            return true
        }
        // 3. 纯单 token 的技术标识符：邮箱、bundle id、域名、带路径文件名、十六进制、版本号、CLI 参数、KEY=VALUE
        if !text.contains(" ") {
            if text.contains("@") && text.contains(".") { return true }
            if text.hasPrefix("--") || (text.hasPrefix("-") && text.count <= 4) { return true }
            if lower.hasPrefix("0x") && text.dropFirst(2).allSatisfy({ $0.isHexDigit }) { return true }
            if (lower.hasPrefix("v") || lower.hasPrefix("r")) && text.count >= 2 {
                let rest = text.dropFirst()
                if rest.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) { return true }
            }
            if text.contains("/") && text.range(of: #"^[A-Za-z0-9._~/-]+$"#, options: .regularExpression) != nil {
                return true
            }
            // com.apple.Terminal / local.chen.termisland / foo.swift
            if text.range(of: #"^[a-z0-9_-]+(\.[a-z0-9_-]+){1,}$"#, options: .regularExpression) != nil {
                return true
            }
            // PID=82762 / PPID=1 / ENV=prod
            if text.range(of: #"^[A-Z0-9_]+=[A-Za-z0-9._:/-]+$"#, options: .regularExpression) != nil {
                return true
            }
        }
        // 4. 纯数值 + 常见单位（142 MB, 12.3ms, 440 tok/s, 2560 × 1600, 12px）
        if text.range(
            of: #"^[\d.,\s×xX:/+-]+(ms|s|us|ns|B|KB|MB|GB|TB|Hz|kHz|MHz|GHz|px|pt|em|rem|fps|tok/s|%|°C|°F)$"#,
            options: .regularExpression
        ) != nil {
            return true
        }
        // 5. 常见多 token KEY=VAL 行（如 "PID=82762 PPID=1 PGID=82762"）
        let tokens = text.split(whereSeparator: { $0.isWhitespace })
        if tokens.count >= 2 && tokens.allSatisfy({
            $0.range(of: #"^[A-Za-z0-9_.-]+=[A-Za-z0-9._:/-]+$"#, options: .regularExpression) != nil
        }) {
            return true
        }
        // 6. 明显的单行 shell 命令（首词是典型 CLI 工具且含参数/路径）
        if tokens.count >= 2 {
            let first = tokens[0].lowercased()
            let cliHeads: Set<String> = [
                "git", "swift", "xcodebuild", "codesign", "curl", "ssh", "scp", "npm", "pnpm",
                "yarn", "bun", "pip", "pip3", "python", "python3", "brew", "docker", "kubectl",
                "chmod", "chown", "mkdir", "rm", "cp", "mv", "ls", "cd", "cat", "grep", "rg",
                "sed", "awk", "ps", "pkill", "launchctl", "osascript", "open", "plutil", "sips",
                "tccutil", "security", "defaults",
            ]
            if cliHeads.contains(first) && tokens.dropFirst().contains(where: {
                $0.hasPrefix("-") || $0.contains("/") || $0.contains(".") || $0.contains("=")
            }) {
                return true
            }
        }
        return false
    }

    /// 单个纯英文词判断：过滤 snake_case、camelCase/PascalBrand、纯短缩写、代码符号；保留常规 UI 单词（Settings, Cancel, Done...）。
    private static func isUntranslatableSingleToken(_ token: String) -> Bool {
        let stripped = token.trimmingCharacters(in: CharacterSet.punctuationCharacters)
        guard stripped.count >= 2 else { return true }
        // snake_case / kebab-case 带数字或下划线
        if stripped.contains("_") { return true }
        // 纯短全大写缩写（<= 4 字母，如 OK, ID, UI, AI, API, URL, SSH, PNG, JSON, CPU）
        if stripped.count <= 4 && stripped.unicodeScalars.allSatisfy({ (65...90).contains($0.value) || (48...57).contains($0.value) }) {
            return true
        }
        // 含数字+字母混合代码/模型名（如 qwen4-35b-a3b, v0.3.0, ttys022, arm64, x86_64）
        if stripped.contains(where: \.isNumber) && stripped.contains(where: \.isLetter) {
            return true
        }
        // 内部大小写跃迁（camelCase / BrandName，如 handleClick, macOS, GitHub, NotchDeck, VSCode）
        let scalars = Array(stripped.unicodeScalars)
        for i in 1..<scalars.count {
            let prev = scalars[i - 1].value
            let cur = scalars[i].value
            if (97...122).contains(prev) && (65...90).contains(cur) {
                return true
            }
        }
        return false
    }

    private static func isHan(_ s: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value)
    }

    private static func isKana(_ s: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(s.value)
    }

    private static func isHangul(_ s: Unicode.Scalar) -> Bool {
        (0xAC00...0xD7AF).contains(s.value)
    }

    private static func isCJK(_ s: Unicode.Scalar) -> Bool {
        isHan(s) || isKana(s) || isHangul(s)
    }

    private static func isASCIIAlpha(_ s: Unicode.Scalar) -> Bool {
        (65...90).contains(s.value) || (97...122).contains(s.value)
    }

    // MARK: - 几何合并（同行横向合并 + 垂直段落合并 + 视觉阅读排序）

    /// 将同一视觉行内被字体/颜色/轻微小间距拆开的碎片合并为完整短语，同时保留分栏/独立按钮边界。
    static func mergeSameLine(_ blocks: [OCRTextBlock]) -> [OCRTextBlock] {
        guard blocks.count > 1 else { return blocks }
        // 按行中心粗排 + 从左到右
        let sorted = blocks.sorted { a, b in
            let rowBand = max(6, min(a.rect.height, b.rect.height) * 0.5)
            if abs(a.rect.midY - b.rect.midY) > rowBand { return a.rect.midY < b.rect.midY }
            return a.rect.minX < b.rect.minX
        }

        var merged: [OCRTextBlock] = []
        for cur in sorted {
            if let idx = merged.lastIndex(where: { canMergeSameLine(left: $0, right: cur) }) {
                var prev = merged[idx]
                let joiner = needsSpaceBetween(prev.text, cur.text) ? " " : ""
                prev.text += joiner + cur.text
                prev.rect = prev.rect.union(cur.rect)
                merged[idx] = prev
            } else {
                merged.append(cur)
            }
        }
        return merged
    }

    private static func canMergeSameLine(left: OCRTextBlock, right: OCRTextBlock) -> Bool {
        guard left.lineCount == 1, right.lineCount == 1 else { return false }
        let h1 = left.rect.height
        let h2 = right.rect.height
        let maxH = max(h1, h2)
        let minH = min(h1, h2)
        guard maxH > 0, minH / maxH >= 0.65 else { return false }

        let overlapY = min(left.rect.maxY, right.rect.maxY) - max(left.rect.minY, right.rect.minY)
        guard overlapY >= minH * 0.55 else { return false }
        guard abs(left.rect.midY - right.rect.midY) <= maxH * 0.35 else { return false }

        let hGap = right.rect.minX - left.rect.maxX
        // 仅合并同一短语内的小空隙（<= 1.1x 行高），避免误合并相邻列或并排独立按钮
        return hGap >= -maxH * 0.35 && hGap <= maxH * 1.1
    }

    /// 将垂直相邻、左对齐且行高接近的行合并为同一段落块，并按视觉阅读顺序输出。
    static func mergeParagraphs(_ blocks: [OCRTextBlock]) -> [OCRTextBlock] {
        guard blocks.count > 1 else { return blocks }
        let sorted = blocks.sorted { a, b in
            if abs(a.rect.minY - b.rect.minY) > 4 { return a.rect.minY < b.rect.minY }
            return a.rect.minX < b.rect.minX
        }

        var merged: [OCRTextBlock] = []
        for cur in sorted {
            if let idx = merged.lastIndex(where: { canMergeParagraph(upper: $0, lower: cur) }) {
                var prev = merged[idx]
                let joiner = needsSpaceBetween(prev.text, cur.text) ? " " : ""
                prev.text += joiner + cur.text
                prev.rect = prev.rect.union(cur.rect)
                prev.lineCount += cur.lineCount
                merged[idx] = prev
            } else {
                merged.append(cur)
            }
        }
        return merged.sorted { a, b in
            if abs(a.rect.minY - b.rect.minY) > 12 { return a.rect.minY < b.rect.minY }
            return a.rect.minX < b.rect.minX
        }
    }

    private static func canMergeParagraph(upper: OCRTextBlock, lower: OCRTextBlock) -> Bool {
        let upperLineH = upper.rect.height / CGFloat(max(upper.lineCount, 1))
        let lowerLineH = lower.rect.height / CGFloat(max(lower.lineCount, 1))
        let maxH = max(upperLineH, lowerLineH)
        let minH = min(upperLineH, lowerLineH)
        guard maxH > 0, minH / maxH >= 0.72 else { return false }

        let vGap = lower.rect.minY - upper.rect.maxY
        guard vGap >= -maxH * 0.25 && vGap <= maxH * 0.58 else { return false }

        let overlapX = min(upper.rect.maxX, lower.rect.maxX) - max(upper.rect.minX, lower.rect.minX)
        let minW = min(upper.rect.width, lower.rect.width)
        guard minW > 0, overlapX >= minW * 0.35 else { return false }

        let leftDiff = abs(upper.rect.minX - lower.rect.minX)
        let centerDiff = abs(upper.rect.midX - lower.rect.midX)
        return leftDiff <= maxH * 1.4 || centerDiff <= maxH * 0.8
    }

    private static func needsSpaceBetween(_ a: String, _ b: String) -> Bool {
        guard let last = a.unicodeScalars.last, let first = b.unicodeScalars.first else { return false }
        if isCJK(last) || isCJK(first) { return false }
        return !CharacterSet.whitespaces.contains(last) && !CharacterSet.whitespaces.contains(first)
    }
}

// MARK: - 本地整理器（目标语言过滤 + 去重 + 缓存命中分流）

enum TranslationOrganizer {
    static func buildPlan(
        from blocks: [PreparedOCRBlock],
        target: TranslationTarget,
        cache: TranslationCache = .shared,
        useCache: Bool = true
    ) -> TranslationPlan {
        var candidates: [PreparedOCRBlock] = []
        var skipped = 0
        for b in blocks {
            if ScreenshotOCR.needsTranslation(b.text, target: target) {
                candidates.append(b)
            } else {
                skipped += 1
            }
        }

        var cachedOverlays: [TranslationOverlay] = []
        var uniqueTexts: [String] = []
        var uniqueToBlocks: [[PreparedOCRBlock]] = []
        var seenIndex: [String: Int] = [:]
        var dedupSaved = 0

        for b in candidates {
            let normalized = sanitizeForSingleLine(b.text)
            if useCache, let cached = cache.get(target: target, text: normalized) {
                cachedOverlays.append(TranslationOverlay(
                    rect: b.rect,
                    originalText: b.text,
                    translatedText: cached,
                    lineCount: b.lineCount,
                    backgroundColor: b.backgroundColor,
                    textColor: b.textColor
                ))
                continue
            }
            if let existingIdx = seenIndex[normalized] {
                uniqueToBlocks[existingIdx].append(b)
                dedupSaved += 1
            } else {
                let idx = uniqueTexts.count
                seenIndex[normalized] = idx
                uniqueTexts.append(normalized)
                uniqueToBlocks.append([b])
            }
        }

        return TranslationPlan(
            candidateBlocks: candidates,
            cachedOverlays: cachedOverlays,
            uniqueTexts: uniqueTexts,
            uniqueToBlocks: uniqueToBlocks,
            skippedCount: skipped,
            dedupSavedCount: dedupSaved
        )
    }

    static func sanitizeForSingleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 覆盖译文渲染

extension ScreenshotRenderer {
    static func drawTranslationOverlays(
        _ overlays: [TranslationOverlay],
        canvasSize: CGSize,
        in ctx: CGContext
    ) {
        let canvasBounds = CGRect(origin: .zero, size: canvasSize)
        for item in overlays {
            let translated = item.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !translated.isEmpty,
                  translated != item.originalText.trimmingCharacters(in: .whitespacesAndNewlines) else {
                continue
            }
            let bgRect = item.rect.insetBy(dx: -2.5, dy: -2).intersection(canvasBounds)
            guard bgRect.width >= 6, bgRect.height >= 6 else { continue }

            ctx.saveGState()
            let radius = min(4, min(bgRect.width, bgRect.height) * 0.22)
            let path = CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(item.backgroundColor.cgColor.copy(alpha: 0.97) ?? item.backgroundColor.cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            let textRect = bgRect.insetBy(dx: 3, dy: 1.5)
            guard textRect.width >= 6, textRect.height >= 6 else { continue }

            let (font, measured) = fittedFont(
                for: translated,
                in: textRect.size,
                lineCount: item.lineCount
            )
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byWordWrapping
            para.alignment = .left
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: item.textColor.nsColor,
                .paragraphStyle: para,
            ]
            let attr = NSAttributedString(string: translated, attributes: attrs)
            let yOffset = max(0, (textRect.height - measured.height) / 2)
            let drawRect = CGRect(
                x: textRect.minX,
                y: textRect.minY + yOffset,
                width: textRect.width,
                height: textRect.height - yOffset
            )
            attr.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        }
    }

    private static func fittedFont(
        for text: String,
        in size: CGSize,
        lineCount: Int
    ) -> (NSFont, CGSize) {
        let approxLineH = size.height / CGFloat(max(lineCount, 1))
        let maxFont = max(10, min(34, approxLineH * 0.80))
        let minFont: CGFloat = 8.5
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping

        var current = maxFont
        var bestFont = NSFont.systemFont(ofSize: minFont, weight: .medium)
        var bestSize = size
        while current >= minFont {
            let f = NSFont.systemFont(ofSize: current, weight: .medium)
            let attrs: [NSAttributedString.Key: Any] = [.font: f, .paragraphStyle: para]
            let box = (text as NSString).boundingRect(
                with: NSSize(width: size.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            )
            bestFont = f
            bestSize = box.size
            if ceil(box.height) <= size.height + 1 && ceil(box.width) <= size.width + 1 {
                return (f, box.size)
            }
            current -= 0.75
        }
        return (bestFont, bestSize)
    }
}

// MARK: - OpenAI 兼容翻译客户端（单次 SSE 流式 TSV + 1-pass VLM 视觉兜底）

struct TranslationConfig: Equatable, Sendable {
    var baseURL: String
    var model: String
    var keychainService: String
    var customAPIKey: String
    var target: TranslationTarget
    var engine: TranslationEngineMode = .fastOCR
}

/// 逐行流式解析 `<id>\t<translation>`，自动跳过 `<think>...</think>` 和代码围栏。
struct StreamingTSVLineParser {
    private let expectedCount: Int
    private var buffer = ""
    private var fullOutput = ""
    private var inThink = false
    private(set) var emittedIndices: Set<Int> = []

    init(expectedCount: Int) {
        self.expectedCount = expectedCount
    }

    var rawAccumulated: String { fullOutput }

    mutating func feed(_ delta: String) -> [(Int, String)] {
        guard !delta.isEmpty else { return [] }
        fullOutput += delta
        buffer += delta
        stripThinkSegments()

        var results: [(Int, String)] = []
        while let nl = buffer.firstIndex(of: "\n") {
            let line = String(buffer[..<nl])
            buffer.removeSubrange(...nl)
            if let pair = parseLine(line) {
                emittedIndices.insert(pair.0)
                results.append(pair)
            }
        }
        return results
    }

    mutating func finish() -> [(Int, String)] {
        stripThinkSegments()
        let tail = buffer
        buffer = ""
        if let pair = parseLine(tail) {
            emittedIndices.insert(pair.0)
            return [pair]
        }
        return []
    }

    private mutating func stripThinkSegments() {
        while true {
            if inThink {
                if let end = buffer.range(of: "</think>") {
                    buffer.removeSubrange(buffer.startIndex..<end.upperBound)
                    inThink = false
                } else {
                    // 保留最后 8 字符防跨 chunk 切开 "</think>"
                    if buffer.count > 8 {
                        buffer.removeFirst(buffer.count - 8)
                    }
                    return
                }
            } else if let start = buffer.range(of: "<think>") {
                buffer.removeSubrange(start.lowerBound..<start.upperBound)
                inThink = true
            } else {
                return
            }
        }
    }

    private func parseLine(_ rawLine: String) -> (Int, String)? {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("```") else { return nil }

        if let tab = trimmed.firstIndex(of: "\t") {
            let idStr = trimmed[..<tab].trimmingCharacters(in: .whitespaces)
            let val = trimmed[trimmed.index(after: tab)...].trimmingCharacters(in: .whitespaces)
            if let idx = Int(idStr), idx >= 0, idx < expectedCount, !val.isEmpty {
                return (idx, val)
            }
        }
        // 兼容模型偶尔用 `0 | 译文` 或 `0: 译文` 的情况
        for sep in [" | ", ": ", "|"] {
            if let r = trimmed.range(of: sep) {
                let idStr = trimmed[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                let val = trimmed[r.upperBound...].trimmingCharacters(in: .whitespaces)
                if let idx = Int(idStr), idx >= 0, idx < expectedCount, !val.isEmpty {
                    return (idx, val)
                }
            }
        }
        return nil
    }
}

/// 解析 VLM 1-pass 流式 NDJSON 项 `{"box":[x1,y1,x2,y2],"dst":"..."}`。
struct VLMOverlayItem: Equatable, Sendable {
    let normalizedRect: CGRect // 0...1 左上角原点
    let translatedText: String
    let originalText: String
}

enum TranslationClient {
    private static let keyLock = NSLock()
    private static var cachedKeychainService: String?
    private static var cachedKeychainSecret: String?

    enum ClientError: LocalizedError {
        case invalidURL
        case serviceUnavailable(String)
        case invalidResponse(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "翻译服务地址无效"
            case .serviceUnavailable(let m): return m
            case .invalidResponse(let m): return m
            }
        }
    }

    /// 解析 API Key：优先设置里的自定义明文 Key，其次通过钥匙串服务名读取（带内存缓存）。
    static func resolveAPIKey(config: TranslationConfig) -> String? {
        let manual = config.customAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manual.isEmpty { return manual }
        let service = config.keychainService.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !service.isEmpty else { return nil }

        keyLock.lock()
        if cachedKeychainService == service, let cached = cachedKeychainSecret {
            keyLock.unlock()
            return cached
        }
        keyLock.unlock()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-w", "-s", service]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        let secret = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else { return nil }

        keyLock.lock()
        cachedKeychainService = service
        cachedKeychainSecret = secret
        keyLock.unlock()
        return secret
    }

    static func clearKeyCache() {
        keyLock.lock()
        cachedKeychainService = nil
        cachedKeychainSecret = nil
        keyLock.unlock()
    }

    private static func normalizedBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// 探活 `/models`：服务在线且有可用模型则返回 `.available(model)`，否则返回 `.unavailable(reason)`。
    static func checkAvailability(config: TranslationConfig) async -> TranslationServiceState {
        let base = normalizedBaseURL(config.baseURL)
        guard let url = URL(string: "\(base)/models") else {
            return .unavailable(reason: "接口地址格式错误")
        }
        var req = URLRequest(url: url, timeoutInterval: 2.5)
        req.httpMethod = "GET"
        if let key = resolveAPIKey(config: config) {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                return .unavailable(reason: "服务无响应")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return .unavailable(reason: "鉴权失败（HTTP \(http.statusCode)），请检查钥匙串/API Key")
            }
            guard (200..<300).contains(http.statusCode) else {
                return .unavailable(reason: "服务异常（HTTP \(http.statusCode)）")
            }
            let preferred = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
            if let picked = pickActiveModel(from: data, preferred: preferred) {
                return .available(model: picked)
            }
            return .unavailable(reason: "服务在线但暂无已加载模型")
        } catch {
            return .unavailable(reason: "服务离线：\(error.localizedDescription)")
        }
    }

    /// 从 OpenAI `/v1/models` 响应里挑选可用模型（优先匹配配置模型，其次回退首个在线模型）。
    static func pickActiveModel(from data: Data, preferred: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return preferred.isEmpty ? nil : preferred
        }
        let rawList = (obj["data"] as? [[String: Any]]) ?? (obj["models"] as? [[String: Any]]) ?? []
        let activeIDs: [String] = rawList.compactMap { item in
            guard let id = item["id"] as? String, !id.isEmpty else { return nil }
            if let asleep = item["asleep"] as? Bool, asleep { return nil }
            if let status = item["status"] as? [String: Any],
               let value = status["value"] as? String,
               value.lowercased() != "loaded" && value.lowercased() != "ready" {
                return nil
            }
            return id
        }
        if !preferred.isEmpty, activeIDs.contains(preferred) { return preferred }
        if let first = activeIDs.first { return first }
        return nil
    }

    /// 固定 System Prompt（稳定不变，最大化命中本地 Strata 的 KV Prefix Cache）。
    private static func tsvSystemPrompt(for target: TranslationTarget) -> String {
        """
        You are a fast, precise UI screenshot translator.
        \(target.instruction)
        Input format: one item per line as <id>\\t<text>
        Output format: ONLY lines as <id>\\t<translation>
        Rules:
        - Keep exact integer <id> in the same order, one item per line.
        - Keep code identifiers, file paths, URLs, product names, and shortcuts accurate.
        - Keep translations concise so they fit cleanly inside the original UI bounding box.
        - Do not include markdown fences, comments, or extra text.
        """
    }

    /// 单次 SSE 流式批量翻译（`id\t译文` 紧凑协议）：每收到一行立刻通过 `onItem` 回调上屏。
    static func translateStreaming(
        texts: [String],
        model: String,
        config: TranslationConfig,
        onItem: @Sendable (Int, String) async -> Void
    ) async throws -> [String] {
        guard !texts.isEmpty else { return [] }
        let base = normalizedBaseURL(config.baseURL)
        guard let url = URL(string: "\(base)/chat/completions") else {
            throw ClientError.invalidURL
        }

        let userBody = texts.enumerated()
            .map { "\($0.offset)\t\(TranslationOrganizer.sanitizeForSingleLine($0.element))" }
            .joined(separator: "\n")

        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": tsvSystemPrompt(for: config.target)],
                ["role": "user", "content": userBody],
            ],
            "temperature": 0.1,
            "stream": true,
            "chat_template_kwargs": ["enable_thinking": false],
        ]

        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let key = resolveAPIKey(config: config) {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw ClientError.serviceUnavailable("翻译服务无响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ClientError.serviceUnavailable("翻译请求失败（HTTP \(http.statusCode)）")
        }

        var results = texts
        var parser = StreamingTSVLineParser(expectedCount: texts.count)

        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else { continue }
            let payloadStr = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payloadStr == "[DONE]" { break }
            guard let data = payloadStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let piece = delta["content"] as? String,
                  !piece.isEmpty else { continue }

            for (idx, translated) in parser.feed(piece) {
                results[idx] = translated
                await onItem(idx, translated)
            }
        }

        for (idx, translated) in parser.finish() {
            results[idx] = translated
            await onItem(idx, translated)
        }

        // 兜底：若第三方模型忽略 TSV 返回了 JSON，仍做完整解析不报错
        if parser.emittedIndices.isEmpty,
           let fallback = parseTranslations(parser.rawAccumulated, expectedCount: texts.count, fallbacks: texts) {
            for (idx, translated) in fallback.enumerated() {
                results[idx] = translated
                await onItem(idx, translated)
            }
            return results
        }

        guard !parser.emittedIndices.isEmpty else {
            throw ClientError.invalidResponse("模型返回内容无法解析为译文")
        }
        return results
    }

    /// 1-pass VLM 视觉流式识别 + 翻译：单次请求直接看图输出 NDJSON `{"box":[x1,y1,x2,y2],"dst":"..."}`。
    /// 用于 Vision 空检出兜底，或用户主动切换「AI 视觉整图」模式。
    static func translateImageWithVLM(
        cgImage: CGImage,
        model: String,
        config: TranslationConfig,
        onItem: @Sendable (VLMOverlayItem) async -> Void
    ) async throws -> [VLMOverlayItem] {
        let base = normalizedBaseURL(config.baseURL)
        guard let url = URL(string: "\(base)/chat/completions") else {
            throw ClientError.invalidURL
        }
        guard let jpegData = await Task.detached(priority: .userInitiated, operation: {
            encodeDownscaledJPEG(cgImage: cgImage, maxDimension: 1280, quality: 0.78)
        }).value else {
            throw ClientError.invalidResponse("无法压缩截图用于视觉识别")
        }

        let b64 = jpegData.base64EncodedString()
        let prompt = """
        Identify ONLY the text regions in this screenshot that need translation and translate them.
        \(config.target.instruction)
        \(config.target.vlmSkipRule)
        Output NDJSON: one compact JSON object per line, top-to-bottom reading order:
        {"box":[x1,y1,x2,y2],"dst":"translated text"}
        Coordinates are integers 0..1000 (x1,y1 top-left; x2,y2 bottom-right).
        No markdown fences, no array brackets, no extra text.
        """

        let payload: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": prompt],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)"]],
                    ],
                ]
            ],
            "temperature": 0.1,
            "stream": true,
            "chat_template_kwargs": ["enable_thinking": false],
        ]

        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let key = resolveAPIKey(config: config) {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw ClientError.serviceUnavailable("视觉翻译服务无响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ClientError.serviceUnavailable("视觉翻译请求失败（HTTP \(http.statusCode)）")
        }

        var buffer = ""
        var fullRaw = ""
        var emitted: [VLMOverlayItem] = []

        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else { continue }
            let payloadStr = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payloadStr == "[DONE]" { break }
            guard let data = payloadStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let piece = delta["content"] as? String,
                  !piece.isEmpty else { continue }

            fullRaw += piece
            buffer += piece
            while let nl = buffer.firstIndex(of: "\n") {
                let one = String(buffer[..<nl])
                buffer.removeSubrange(...nl)
                if let item = parseVLMJSONLine(one) {
                    emitted.append(item)
                    await onItem(item)
                }
            }
        }
        if let tail = parseVLMJSONLine(buffer) {
            emitted.append(tail)
            await onItem(tail)
        }

        // 若模型输出了整段 JSON 数组 [{...}, {...}]，兜底提取
        if emitted.isEmpty {
            let parsed = parseVLMJSONArray(fullRaw)
            for item in parsed {
                emitted.append(item)
                await onItem(item)
            }
        }
        return emitted
    }

    static func parseVLMJSONLine(_ raw: String) -> VLMOverlayItem? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(",") { s.removeLast() }
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else { return nil }
        let slice = String(s[a...b])
        guard let data = slice.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return makeVLMItem(from: dict)
    }

    static func parseVLMJSONArray(_ raw: String) -> [VLMOverlayItem] {
        guard let slice = extractDelimited(in: raw, open: "[", close: "]"),
              let data = slice.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap(makeVLMItem(from:))
    }

    private static func makeVLMItem(from dict: [String: Any]) -> VLMOverlayItem? {
        guard let dst = (dict["dst"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !dst.isEmpty,
              let rawBox = dict["box"] as? [Any], rawBox.count == 4 else { return nil }
        let nums: [CGFloat] = rawBox.compactMap { v in
            if let d = v as? Double { return CGFloat(d) }
            if let i = v as? Int { return CGFloat(i) }
            return nil
        }
        guard nums.count == 4 else { return nil }
        let scale: CGFloat = nums.max() ?? 0 > 1.5 ? 1000.0 : 1.0
        let x1 = max(0, min(1, nums[0] / scale))
        let y1 = max(0, min(1, nums[1] / scale))
        let x2 = max(0, min(1, nums[2] / scale))
        let y2 = max(0, min(1, nums[3] / scale))
        guard x2 > x1, y2 > y1 else { return nil }
        let src = (dict["src"] as? String) ?? ""
        return VLMOverlayItem(
            normalizedRect: CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1),
            translatedText: dst,
            originalText: src
        )
    }

    static func encodeDownscaledJPEG(cgImage: CGImage, maxDimension: Int, quality: CGFloat) -> Data? {
        let pxW = cgImage.width
        let pxH = cgImage.height
        guard pxW > 0, pxH > 0 else { return nil }
        let ratio = min(1.0, Double(maxDimension) / Double(max(pxW, pxH)))
        let w = max(2, Int((Double(pxW) * ratio).rounded()))
        let h = max(2, Int((Double(pxH) * ratio).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let g = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = g
        g.imageInterpolation = .high
        NSImage(cgImage: cgImage, size: NSSize(width: w, height: h))
            .draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    /// 兼容旧调用的一次性非流式翻译入口（内部委托给流式接口）。
    static func translate(
        texts: [String],
        model: String,
        config: TranslationConfig
    ) async throws -> [String] {
        try await translateStreaming(texts: texts, model: model, config: config) { _, _ in }
    }

    /// 解析模型返回的译文：支持编号字典 `{"0": "..."}` 和数组 `["..."]`，自动剥离 `<think>` 与代码围栏。
    static func parseTranslations(_ raw: String, expectedCount: Int, fallbacks: [String]) -> [String]? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if let start = cleaned.range(of: "<think>"), let end = cleaned.range(of: "</think>"),
           start.lowerBound < end.upperBound {
            cleaned.removeSubrange(start.lowerBound..<end.upperBound)
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if cleaned.hasPrefix("```") {
            let lines = cleaned.components(separatedBy: .newlines)
            if lines.count >= 2 {
                let body = lines.dropFirst()
                let trimmedLines = body.last?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true
                    ? Array(body.dropLast()) : Array(body)
                cleaned = trimmedLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if let objSlice = extractDelimited(in: cleaned, open: "{", close: "}"),
           let data = objSlice.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var out: [String] = []
            var matched = 0
            for i in 0..<expectedCount {
                if let s = dict["\(i)"] as? String {
                    out.append(s)
                    matched += 1
                } else {
                    out.append(i < fallbacks.count ? fallbacks[i] : "")
                }
            }
            if matched > 0 { return out }
        }

        if let arrSlice = extractDelimited(in: cleaned, open: "[", close: "]"),
           let data = arrSlice.data(using: .utf8),
           let arr = try? JSONDecoder().decode([String].self, from: data),
           arr.count == expectedCount {
            return arr
        }

        return nil
    }

    private static func extractDelimited(in text: String, open: Character, close: Character) -> String? {
        guard let a = text.firstIndex(of: open), let b = text.lastIndex(of: close), a < b else { return nil }
        return String(text[a...b])
    }
}
