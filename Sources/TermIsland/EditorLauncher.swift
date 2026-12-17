import AppKit

/// 用编辑器打开会话所在目录。目录取自该 tty 上 agent 进程（没有则取 shell）的工作目录。
@MainActor
enum EditorLauncher {
    struct Editor: Identifiable, Hashable {
        let bundleID: String
        let name: String
        var id: String { bundleID }
    }

    /// 常见编辑器，只展示本机已安装的。
    static let known: [(String, String)] = [
        ("com.microsoft.VSCode", "Visual Studio Code"),
        ("com.microsoft.VSCodeInsiders", "VS Code Insiders"),
        ("com.todesktop.230313mixtzn", "Cursor"),
        ("com.exafunction.windsurf", "Windsurf"),
        ("dev.zed.Zed", "Zed"),
        ("com.sublimetext.4", "Sublime Text"),
        ("com.jetbrains.intellij", "IntelliJ IDEA"),
        ("com.jetbrains.WebStorm", "WebStorm"),
        ("com.jetbrains.pycharm", "PyCharm"),
        ("com.jetbrains.goland", "GoLand"),
        ("com.panic.Nova", "Nova"),
        ("com.barebones.bbedit", "BBEdit"),
        ("com.apple.dt.Xcode", "Xcode"),
        ("com.apple.finder", "Finder"),
    ]

    static func appURL(_ bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func name(for bundleID: String) -> String {
        if let k = known.first(where: { $0.0 == bundleID }) { return k.1 }
        if let url = appURL(bundleID) { return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "") }
        return bundleID
    }

    /// 已安装的常见编辑器 + 当前选中的自定义应用。
    static func available(including current: String) -> [Editor] {
        var list = known.filter { appURL($0.0) != nil }.map { Editor(bundleID: $0.0, name: $0.1) }
        if !list.contains(where: { $0.bundleID == current }), appURL(current) != nil {
            list.insert(Editor(bundleID: current, name: name(for: current)), at: 0)
        }
        return list
    }

    static var currentName: String { name(for: AppSettings.shared.editorBundleID) }

    /// 让用户从「应用程序」里挑一个 .app 作为默认编辑器。
    static func chooseCustomApp() {
        let panel = NSOpenPanel()
        panel.title = "选择用来打开目录的应用"
        panel.prompt = "选择"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        AppSettings.shared.editorBundleID = id
    }

    static func open(_ item: TermItem, with bundleID: String? = nil) {
        let tty = item.id
        let target = bundleID ?? AppSettings.shared.editorBundleID
        Task.detached(priority: .userInitiated) {
            guard let dir = workingDirectory(tty: tty) else {
                await MainActor.run { NSSound.beep() }
                NSLog("TermIsland: 取不到 %@ 的工作目录", tty)
                return
            }
            await MainActor.run { openDirectory(dir, bundleID: target) }
        }
    }

    static func revealInFinder(_ item: TermItem) {
        open(item, with: "com.apple.finder")
    }

    private static func openDirectory(_ dir: URL, bundleID: String) {
        // 编辑器被卸载时退回 Finder
        guard let app = appURL(bundleID) ?? appURL("com.apple.finder") else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([dir], withApplicationAt: app, configuration: config) { _, error in
            if let error { NSLog("TermIsland: 打开目录失败 %@", error.localizedDescription) }
        }
    }

    // MARK: - 取工作目录（后台线程）

    nonisolated static func workingDirectory(tty: String) -> URL? {
        let short = tty.replacingOccurrences(of: "/dev/", with: "")
        guard let ps = run("/bin/ps", ["-t", short, "-o", "pid=,comm="]) else { return nil }
        var agentPid: String?
        var shellPid: String?
        for line in ps.split(separator: "\n") {
            let parts = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let pid = String(parts[0])
            let comm = (String(parts[1]) as NSString).lastPathComponent
            if agentPid == nil, TerminalProbe.agentNames.contains(comm) { agentPid = pid }
            if comm.hasPrefix("-") || comm.hasSuffix("sh") { shellPid = pid }
        }
        guard let pid = agentPid ?? shellPid,
              let out = run("/usr/sbin/lsof", ["-a", "-p", pid, "-d", "cwd", "-Fn"]) else { return nil }
        guard let line = out.split(separator: "\n").first(where: { $0.hasPrefix("n") }) else { return nil }
        let path = String(line.dropFirst())
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    nonisolated private static func run(_ exe: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
