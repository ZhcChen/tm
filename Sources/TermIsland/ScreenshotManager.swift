import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// 全局快捷键定义（使用 Carbon virtual keyCode + Carbon 修饰键位掩码）。
struct ShortcutSpec: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    /// 默认截图快捷键：⇧⌘X
    static let defaultScreenshot = ShortcutSpec(
        keyCode: UInt32(kVK_ANSI_X),
        modifiers: UInt32(cmdKey | shiftKey)
    )

    var isValid: Bool { modifiers != 0 }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }

    static func from(event: NSEvent) -> ShortcutSpec? {
        let mods = carbonModifiers(from: event.modifierFlags.intersection(.deviceIndependentFlagsMask))
        guard mods != 0 else { return nil }
        return ShortcutSpec(keyCode: UInt32(event.keyCode), modifiers: mods)
    }

    var displayString: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        s += Self.keyName(for: keyCode)
        return s
    }

    private static let keyNames: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C", UInt32(kVK_ANSI_D): "D",
        UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F", UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H",
        UInt32(kVK_ANSI_I): "I", UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O", UInt32(kVK_ANSI_P): "P",
        UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R", UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T",
        UInt32(kVK_ANSI_U): "U", UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2", UInt32(kVK_ANSI_3): "3",
        UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5", UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7",
        UInt32(kVK_ANSI_8): "8", UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_ANSI_Minus): "-", UInt32(kVK_ANSI_Equal): "=",
        UInt32(kVK_ANSI_LeftBracket): "[", UInt32(kVK_ANSI_RightBracket): "]",
        UInt32(kVK_ANSI_Semicolon): ";", UInt32(kVK_ANSI_Quote): "'",
        UInt32(kVK_ANSI_Comma): ",", UInt32(kVK_ANSI_Period): ".",
        UInt32(kVK_ANSI_Slash): "/", UInt32(kVK_ANSI_Backslash): "\\",
        UInt32(kVK_ANSI_Grave): "`",
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥",
        UInt32(kVK_Delete): "⌫", UInt32(kVK_ForwardDelete): "⌦", UInt32(kVK_Escape): "⎋",
        UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→",
        UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15", UInt32(kVK_F16): "F16",
        UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18", UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20",
    ]

    static func keyName(for keyCode: UInt32) -> String {
        keyNames[keyCode] ?? "Key\(keyCode)"
    }
}

/// 全局截图快捷键注册与系统交互式截图调用（基于 Carbon RegisterEventHotKey + /usr/sbin/screencapture）。
@MainActor
final class ScreenshotManager: ObservableObject {
    static let shared = ScreenshotManager()

    @Published private(set) var registerError: String?
    @Published private(set) var lastCaptureError: String?
    @Published private(set) var isCapturing = false
    @Published private(set) var isRecording = false

    /// 截图前回调（用于先收起展开中的灵动岛，返回 true 表示原本处于展开状态需稍候动画）。
    var onBeforeCapture: (() -> Bool)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var cancellables = Set<AnyCancellable>()
    private var started = false

    private static let hotKeySignature: OSType = 0x544D_5348 // "TMSH"
    private static let hotKeyIDValue: UInt32 = 1

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        installHandlerIfNeeded()

        let settings = AppSettings.shared
        settings.$screenshotEnabled
            .removeDuplicates()
            .combineLatest(settings.$screenshotShortcut.removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                self?.syncHotKey()
            }
            .store(in: &cancellables)
    }

    func setRecording(_ recording: Bool) {
        isRecording = recording
        syncHotKey()
    }

    func syncHotKey() {
        unregisterHotKey()
        let settings = AppSettings.shared
        guard settings.screenshotEnabled, !isRecording else {
            registerError = nil
            return
        }
        let spec = settings.screenshotShortcut
        guard spec.isValid else {
            registerError = "快捷键至少需要一个修饰键（⌘ / ⌃ / ⌥ / ⇧）"
            return
        }

        let hkID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIDValue)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            spec.keyCode,
            spec.modifiers,
            hkID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRef = ref
            registerError = nil
        } else if status == OSStatus(eventHotKeyExistsErr) {
            registerError = "快捷键 \(spec.displayString) 已被其他应用占用"
        } else {
            registerError = "注册快捷键失败（错误码 \(status)）"
        }
    }

    private func unregisterHotKey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard err == noErr,
                  hkID.signature == ScreenshotManager.hotKeySignature,
                  hkID.id == ScreenshotManager.hotKeyIDValue else {
                return OSStatus(eventNotHandledErr)
            }
            let manager = Unmanaged<ScreenshotManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in manager.capture() }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
    }

    /// 触发全屏冻结选区截图：拖拽选区、左键单击截当前屏全屏、右键/Esc 取消。
    func capture() {
        guard !isCapturing else { return }
        isCapturing = true
        lastCaptureError = nil
        ScreenshotOverlayController.shared.cancelIfOpen()
        ScreenshotEditorController.shared.closeIfOpen()
        let wasExpanded = onBeforeCapture?() ?? false

        let settings = AppSettings.shared
        let editAfter = settings.screenshotEditAfterCapture
        let playSound = settings.screenshotPlaySound
        let saveToFile = settings.screenshotSaveToFile
        let saveFolder = settings.screenshotSaveFolder

        let delay: TimeInterval = wasExpanded ? 0.16 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.captureAllScreensAndShowOverlay(
                editAfter: editAfter,
                playSound: playSound,
                saveToFile: saveToFile,
                saveFolder: saveFolder
            )
        }
    }

    private func captureAllScreensAndShowOverlay(
        editAfter: Bool,
        playSound: Bool,
        saveToFile: Bool,
        saveFolder: String
    ) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            isCapturing = false
            return
        }
        let primaryHeight = screens[0].frame.height
        let rectArgs: [String?] = screens.map { s in
            if screens.count == 1 { return nil }
            let f = s.frame
            let cgX = Int(f.minX.rounded())
            let cgY = Int((primaryHeight - f.maxY).rounded())
            let cgW = Int(f.width.rounded())
            let cgH = Int(f.height.rounded())
            return "\(cgX),\(cgY),\(cgW),\(cgH)"
        }

        Task.detached(priority: .userInitiated) {
            let results = rectArgs.map { Self.captureScreenSync(rectArg: $0) }

            await MainActor.run { [weak self] in
                guard let self else { return }
                var slices: [ScreenCaptureSlice] = []
                var firstErr: String?
                for (screen, res) in zip(screens, results) {
                    switch res {
                    case .success(let data):
                        if let nsImg = NSImage(data: data),
                           let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                            slices.append(ScreenCaptureSlice(
                                screen: screen,
                                cgImage: cgImg,
                                logicalSize: screen.frame.size
                            ))
                        } else if firstErr == nil {
                            firstErr = "无法解码屏幕截图"
                        }
                    case .failure(let e):
                        if firstErr == nil { firstErr = e.localizedDescription }
                    }
                }
                guard !slices.isEmpty else {
                    self.isCapturing = false
                    self.lastCaptureError = firstErr ?? "无法截取屏幕，请确认已开启「屏幕与系统音频录制」权限"
                    NSSound.beep()
                    return
                }
                ScreenshotOverlayController.shared.present(slices: slices) { [weak self] picked in
                    guard let self else { return }
                    self.isCapturing = false
                    guard let picked else { return }
                    if playSound { Self.playShutterSound() }
                    if editAfter {
                        ScreenshotEditorController.shared.present(
                            cgImage: picked.cgImage,
                            canvasSize: picked.logicalSize,
                            saveToFile: saveToFile,
                            saveFolder: saveFolder,
                            onError: { [weak self] msg in self?.lastCaptureError = msg }
                        )
                    } else if let png = ScreenshotCropper.encodePNG(
                        cgImage: picked.cgImage,
                        logicalSize: picked.logicalSize
                    ) {
                        Self.copyPNGToPasteboard(png)
                        if saveToFile {
                            do { try Self.savePNG(png, into: saveFolder) }
                            catch {
                                self.lastCaptureError = "保存截图失败：\(error.localizedDescription)"
                                NSSound.beep()
                            }
                        }
                    }
                }
            }
        }
    }

    nonisolated private static func captureScreenSync(rectArg: String?) -> Result<Data, Error> {
        let tmpURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("NotchDeck-shot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        var args = ["-x", "-t", "png"]
        if let rectArg { args.append("-R\(rectArg)") }
        args.append(tmpURL.path)
        p.arguments = args

        let errPipe = Pipe()
        p.standardError = errPipe
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(error) }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        guard FileManager.default.fileExists(atPath: tmpURL.path),
              let data = try? Data(contentsOf: tmpURL), !data.isEmpty else {
            let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(NSError(
                domain: "NotchDeck.Screenshot",
                code: Int(p.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: msg.isEmpty ? "无法截取屏幕，请检查「屏幕录制」权限" : msg]
            ))
        }
        return .success(data)
    }

    private static func playShutterSound() {
        let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
        if let sound = NSSound(contentsOfFile: path, byReference: true) {
            sound.play()
        } else {
            NSSound(named: NSSound.Name("Pop"))?.play()
        }
    }

    static func copyPNGToPasteboard(_ data: Data) {
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        if let tiff = NSImage(data: data)?.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item])
    }

    static func savePNG(_ data: Data, into folderPath: String) throws {
        let expanded = (folderPath as NSString).expandingTildeInPath
        let dir = URL(fileURLWithPath: expanded, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd-HHmmss"
        let base = "NotchDeck-\(df.string(from: Date()))"
        var dest = dir.appendingPathComponent("\(base).png")
        var idx = 1
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = dir.appendingPathComponent("\(base)-\(idx).png")
            idx += 1
        }
        try data.write(to: dest, options: .atomic)
    }

    static func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择截图保存目录"
        panel.prompt = "选择"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let current = (AppSettings.shared.screenshotSaveFolder as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: current, isDirectory: true)
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AppSettings.shared.screenshotSaveFolder = url.path
    }
}

/// 设置页里的快捷键录制按钮。
struct ShortcutRecorderButton: View {
    @Binding var shortcut: ShortcutSpec
    @ObservedObject private var manager = ScreenshotManager.shared
    @State private var monitor: Any?

    var body: some View {
        Button {
            if monitor == nil { startRecording() } else { stopRecording() }
        } label: {
            Text(monitor != nil ? "请按下快捷键…（Esc 取消）" : shortcut.displayString)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 140)
        }
        .controlSize(.regular)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        manager.setRecording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let mods = ShortcutSpec.carbonModifiers(from: flags)
            if event.keyCode == UInt16(kVK_Escape), mods == 0 {
                stopRecording()
                return nil
            }
            guard let spec = ShortcutSpec.from(event: event) else {
                NSSound.beep()
                return nil
            }
            shortcut = spec
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        manager.setRecording(false)
    }
}
