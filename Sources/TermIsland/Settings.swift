import AppKit
import Combine
import ServiceManagement

/// 用户设置，存于 UserDefaults。
/// 同一状态分组内的排序方式。
enum SortMode: String, CaseIterable, Identifiable {
    case name       // 按目录名 A→Z（默认）
    case recent     // 最近变化在前
    case longest    // 持续最久在前
    var id: String { rawValue }
    var label: String {
        switch self {
        case .name: return "按名称 A→Z（默认）"
        case .recent: return "最近变化在前"
        case .longest: return "持续最久在前"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var pollInterval: Double { didSet { d.set(pollInterval, forKey: "pollInterval") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    @Published var soundName: String { didSet { d.set(soundName, forKey: "soundName") } }
    @Published var flashOnComplete: Bool { didSet { d.set(flashOnComplete, forKey: "flashOnComplete") } }
    @Published var showShells: Bool { didSet { d.set(showShells, forKey: "showShells") } }
    @Published var collapseDelay: Double { didSet { d.set(collapseDelay, forKey: "collapseDelay") } }
    @Published var notifyTurnEnd: Bool { didSet { d.set(notifyTurnEnd, forKey: "notifyTurnEnd") } }
    @Published var showBackgroundCount: Bool { didSet { d.set(showBackgroundCount, forKey: "showBackgroundCount") } }
    /// 灵动岛展开后的最大高度，占屏幕高度的比例
    @Published var islandMaxFraction: Double { didSet { d.set(islandMaxFraction, forKey: "islandMaxFraction") } }
    /// 灵动岛展开后用网格（否则列表）
    @Published var islandGrid: Bool { didSet { d.set(islandGrid, forKey: "islandGrid") } }
    /// 打开会话目录用的应用（bundle id），默认 VS Code
    @Published var editorBundleID: String { didSet { d.set(editorBundleID, forKey: "editorBundleID") } }
    /// 同一状态分组内的排序方式
    @Published var sortMode: SortMode { didSet { d.set(sortMode.rawValue, forKey: "sortMode") } }
    @Published private(set) var launchAtLogin: Bool = false
    @Published private(set) var launchAtLoginError: String?

    static let pollOptions: [Double] = [1, 1.5, 2, 3, 5]
    static let islandHeightOptions: [(Double, String)] = [(0.5, "屏幕高度的 50%"), (0.75, "屏幕高度的 75%（默认）"), (0.9, "屏幕高度的 90%")]
    static let collapseOptions: [(Double, String)] = [(0, "立即"), (0.04, "很快（默认）"), (0.15, "稍缓"), (0.35, "较慢")]

    /// 系统自带提示音名称。
    static let systemSounds: [String] = {
        let dir = URL(fileURLWithPath: "/System/Library/Sounds")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let names = files.map { $0.deletingPathExtension().lastPathComponent }.sorted()
        return names.isEmpty ? ["Glass"] : names
    }()

    private init() {
        d.register(defaults: [
            "pollInterval": 1.5, "playSound": true, "soundName": "Glass",
            "flashOnComplete": true, "showShells": false, "collapseDelay": 0.04,
            "notifyTurnEnd": true, "showBackgroundCount": true, "islandMaxFraction": 0.75, "islandGrid": false, "editorBundleID": "com.microsoft.VSCode", "sortMode": "name",
        ])
        pollInterval = d.double(forKey: "pollInterval")
        playSound = d.bool(forKey: "playSound")
        soundName = d.string(forKey: "soundName") ?? "Glass"
        flashOnComplete = d.bool(forKey: "flashOnComplete")
        showShells = d.bool(forKey: "showShells")
        collapseDelay = d.double(forKey: "collapseDelay")
        notifyTurnEnd = d.bool(forKey: "notifyTurnEnd")
        showBackgroundCount = d.bool(forKey: "showBackgroundCount")
        islandMaxFraction = d.double(forKey: "islandMaxFraction")
        islandGrid = d.bool(forKey: "islandGrid")
        editorBundleID = d.string(forKey: "editorBundleID") ?? "com.microsoft.VSCode"
        sortMode = SortMode(rawValue: d.string(forKey: "sortMode") ?? "") ?? .name
        refreshLaunchAtLogin()
    }

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLogin()
    }

    func previewSound() {
        NSSound(named: NSSound.Name(soundName))?.play()
    }
}
