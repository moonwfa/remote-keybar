import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

enum KeySynthesizer {
    private static let inputQueue = DispatchQueue(
        label: "io.github.moonwfa.remotekeybar.input",
        qos: .userInteractive
    )

    static func isAccessibilityGranted() -> Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPrompt() {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func sendKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        inputQueue.async {
            guard let source = CGEventSource(stateID: .hidSystemState) else { return }
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
                return
            }

            keyDown.flags = flags
            keyUp.flags = flags

            keyDown.post(tap: .cghidEventTap)
            let holdMicros: useconds_t = (keyCode == CGKeyCode(kVK_Tab) && flags.contains(.maskCommand)) ? 38_000 : 22_000
            usleep(holdMicros)
            keyUp.post(tap: .cghidEventTap)
        }
    }

    static func sendModifierChange(keyCode: CGKeyCode, down: Bool, combinedFlags: CGEventFlags) {
        inputQueue.async {
            guard let source = CGEventSource(stateID: .hidSystemState),
                  let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else {
                return
            }
            event.flags = combinedFlags
            event.post(tap: .cghidEventTap)
        }
    }

    static func smartScroll(up: Bool, excludePanelFrames: [NSRect]) {
        let myBundleID = Bundle.main.bundleIdentifier
        let targetApp = NSWorkspace.shared.frontmostApplication
        let targetPID: pid_t? = {
            if let app = targetApp, app.bundleIdentifier != myBundleID {
                return app.processIdentifier
            }
            return nil
        }()

        let excludeQuartzRects = excludePanelFrames.map { appKitRectToQuartz($0) }

        inputQueue.async {
            guard let pid = targetPID,
                  let targetPoint = findSafeScrollPoint(for: pid, avoiding: excludeQuartzRects) else {
                let fallbackCode = up ? CGKeyCode(kVK_PageUp) : CGKeyCode(kVK_PageDown)
                postSimpleKey(keyCode: fallbackCode, flags: [])
                return
            }

            let originalLocation = CGEvent(source: nil)?.location
            CGWarpMouseCursorPosition(targetPoint)
            usleep(10_000)

            let delta: Int32 = up ? 4 : -4
            if let source = CGEventSource(stateID: .hidSystemState) {
                for _ in 0..<4 {
                    if let wheel = CGEvent(
                        scrollWheelEvent2Source: source,
                        units: .line,
                        wheelCount: 1,
                        wheel1: delta,
                        wheel2: 0,
                        wheel3: 0
                    ) {
                        wheel.post(tap: .cghidEventTap)
                    }
                    usleep(8_000)
                }
            }

            if let originalLocation {
                usleep(10_000)
                CGWarpMouseCursorPosition(originalLocation)
            }
        }
    }

    private static func postSimpleKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(22_000)
        up.post(tap: .cghidEventTap)
    }

    private static func appKitRectToQuartz(_ rect: NSRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
    }

    private static func findSafeScrollPoint(for pid: pid_t, avoiding panelRects: [CGRect]) -> CGPoint? {
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        var bestBounds: CGRect?
        var bestArea: CGFloat = 0

        for entry in rawList {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 120,
                  bounds.height >= 120 else {
                continue
            }
            let area = bounds.width * bounds.height
            if area > bestArea {
                bestArea = area
                bestBounds = bounds
            }
        }

        guard let windowBounds = bestBounds else { return nil }

        let candidates: [CGPoint] = [
            CGPoint(x: windowBounds.midX, y: windowBounds.midY),
            CGPoint(x: windowBounds.minX + windowBounds.width * 0.25, y: windowBounds.midY),
            CGPoint(x: windowBounds.minX + windowBounds.width * 0.75, y: windowBounds.midY),
            CGPoint(x: windowBounds.midX, y: windowBounds.minY + windowBounds.height * 0.28),
            CGPoint(x: windowBounds.midX, y: windowBounds.minY + windowBounds.height * 0.72),
            CGPoint(x: windowBounds.minX + windowBounds.width * 0.22, y: windowBounds.minY + windowBounds.height * 0.28),
            CGPoint(x: windowBounds.minX + windowBounds.width * 0.78, y: windowBounds.minY + windowBounds.height * 0.28)
        ]

        if !panelRects.isEmpty {
            let paddedPanels = panelRects.map { $0.insetBy(dx: -8, dy: -8) }
            for point in candidates where windowBounds.contains(point) && !paddedPanels.contains(where: { $0.contains(point) }) {
                return point
            }
        }

        return CGPoint(x: windowBounds.midX, y: windowBounds.midY)
    }

    static func cycleInputSource() {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: true,
            kTISPropertyInputSourceIsEnabled: true
        ]

        guard let listRef = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] else {
            sendKey(keyCode: CGKeyCode(kVK_Space), flags: .maskControl)
            return
        }

        let candidates = listRef.filter { source in
            guard let typePtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
            let type = Unmanaged<CFString>.fromOpaque(typePtr).takeUnretainedValue()
            return type == kTISTypeKeyboardLayout || type == kTISTypeKeyboardInputMode
        }

        guard candidates.count >= 2 else {
            sendKey(keyCode: CGKeyCode(kVK_Space), flags: .maskControl)
            return
        }

        let currentID: String? = {
            guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
                  let ptr = TISGetInputSourceProperty(current, kTISPropertyInputSourceID) else {
                return nil
            }
            return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        }()

        let currentIndex = candidates.firstIndex { source in
            guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
            let id = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
            return id == currentID
        } ?? -1

        let nextSource = candidates[(currentIndex + 1) % candidates.count]
        TISSelectInputSource(nextSource)
    }

    static func openWeChat() {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.tencent.xinWeChat").first {
            app.activate(options: [.activateAllWindows])
            return
        }
        let url = URL(fileURLWithPath: "/Applications/WeChat.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openAntigravity() {
        if let running = NSWorkspace.shared.runningApplications.first(where: { app in
            let name = app.localizedName?.lowercased() ?? ""
            let bundleID = app.bundleIdentifier?.lowercased() ?? ""
            return name.contains("antigravity") || bundleID.contains("antigravity")
        }) {
            running.activate(options: [.activateAllWindows])
            return
        }

        let candidates = [
            "/Applications/Antigravity.app",
            "/Applications/Antigravity 中文.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: path),
                configuration: NSWorkspace.OpenConfiguration()
            )
            return
        }
    }

    static func openDownloads() {
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        NSWorkspace.shared.open(downloads)
    }

    private static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "org.alacritty"
    ]

    @MainActor
    static func captureFullScreenAndPaste(
        beforeHide: @MainActor @escaping () -> Void,
        afterCaptureShow: @MainActor @escaping () -> Void,
        completion: @MainActor @escaping (Bool, String) -> Void
    ) {
        guard isAccessibilityGranted() else {
            completion(false, "需授权辅助功能")
            return
        }

        let beforeChangeCount = NSPasteboard.general.changeCount
        let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let isTerminal = terminalBundleIDs.contains(frontmostBundleID)

        beforeHide()

        inputQueue.async {
            usleep(120_000)

            // Post macOS built-in fullscreen screenshot-to-clipboard hotkey (⌃⇧⌘3)
            if let source = CGEventSource(stateID: .hidSystemState),
               let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_3), keyDown: true),
               let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_3), keyDown: false) {
                let flags: CGEventFlags = [.maskCommand, .maskShift, .maskControl]
                keyDown.flags = flags
                keyUp.flags = flags
                keyDown.post(tap: .cghidEventTap)
                usleep(30_000)
                keyUp.post(tap: .cghidEventTap)
            }

            var hasNewImage = false
            for _ in 0..<30 {
                usleep(40_000)
                let ready = DispatchQueue.main.sync {
                    Self.pasteboardHasNewImage(since: beforeChangeCount)
                }
                if ready {
                    hasNewImage = true
                    break
                }
            }

            // Fallback to /usr/sbin/screencapture if ⌃⇧⌘3 is disabled or didn't fire
            if !hasNewImage {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                process.arguments = ["-x", "-c"]
                do {
                    try process.run()
                    let deadline = Date().addingTimeInterval(2.0)
                    while process.isRunning && Date() < deadline {
                        usleep(40_000)
                    }
                    if process.isRunning {
                        process.terminate()
                    }
                } catch {
                    // Ignore and check pasteboard result below
                }
                hasNewImage = DispatchQueue.main.sync {
                    Self.pasteboardHasNewImage(since: beforeChangeCount)
                }
            }

            DispatchQueue.main.async {
                afterCaptureShow()
                guard hasNewImage else {
                    completion(false, "截屏失败")
                    return
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                    if isTerminal {
                        sendKey(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskControl)
                        completion(true, "已截屏 ⌃V")
                    } else {
                        sendKey(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
                        completion(true, "已截屏贴图")
                    }
                }
            }
        }
    }

    @MainActor
    private static func pasteboardHasNewImage(since beforeCount: Int) -> Bool {
        let pb = NSPasteboard.general
        guard pb.changeCount != beforeCount else { return false }
        guard let types = pb.types else { return false }
        return types.contains(.png) || types.contains(.tiff)
    }
}
