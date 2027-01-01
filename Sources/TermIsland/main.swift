import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: IslandController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.buildMenu()
        MainActor.assumeIsolated {
            let c = IslandController()
            c.start()
            controller = c
        }
    }

    /// 点 Dock 图标（主界面打开期间）时重新显示主界面
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { controller?.openMain() }
        return true
    }

    @objc func openMain(_ sender: Any?) {
        MainActor.assumeIsolated { controller?.openMain() }
    }

    private static func buildMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu()
        app.addItem(withTitle: "打开主界面", action: #selector(AppDelegate.openMain(_:)), keyEquivalent: "0")
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 NotchDeck", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 NotchDeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "窗口")
        win.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.windowsMenu = win
        return main
    }
}

// 调试：--cwd ttys005 ttys006 …，打印各 tty 解析出的会话目录
if let i = CommandLine.arguments.firstIndex(of: "--cwd") {
    for t in CommandLine.arguments[(i + 1)...] {
        print("\(t) → \(EditorLauncher.workingDirectory(tty: t)?.path ?? "（取不到）")")
    }
    exit(0)
}

if CommandLine.arguments.contains("--selftest") {
    exit(MainActor.assumeIsolated { SelfTest.run() } ? 0 : 1)
}

if CommandLine.arguments.contains("--bench-translate") {
    guard let sample = MainActor.assumeIsolated({ TranslationBenchmark.makeMixedDesktopScreenshot() }) else {
        print("FAIL  无法生成基准测试图")
        exit(1)
    }
    let sem = DispatchSemaphore(value: 0)
    var ok = false
    Task {
        ok = await TranslationBenchmark.run(cgImage: sample.cgImage, logicalSize: sample.logicalSize)
        sem.signal()
    }
    sem.wait()
    exit(ok ? 0 : 1)
}

// 登录时自动启动：--login on|off|status（必须在 .app 包内运行）
if let i = CommandLine.arguments.firstIndex(of: "--login") {
    let svc = SMAppService.mainApp
    let arg = i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1] : "status"
    do {
        switch arg {
        case "on": try svc.register()
        case "off": try svc.unregister()
        case "status": break
        default:
            print("用法：--login on|off|status")
            exit(2)
        }
    } catch {
        print("登录项操作失败：\(error.localizedDescription)")
        exit(1)
    }
    let status = svc.status
    print("login item: \(status == .enabled ? "enabled" : status == .notRegistered ? "notRegistered" : String(describing: status))")
    exit(status == .enabled ? (arg == "off" ? 1 : 0) : (arg == "on" ? 1 : 0))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
