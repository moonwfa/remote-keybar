import AppKit
import SwiftUI

@MainActor
private func renderPreview<V: View>(
    _ view: V,
    dark: Bool,
    to url: URL
) {
    let appearanceName: NSAppearance.Name = dark ? .darkAqua : .aqua
    let scheme: ColorScheme = dark ? .dark : .light
    let appearance = NSAppearance(named: appearanceName)!

    appearance.performAsCurrentDrawingAppearance {
        let wallpaper = LinearGradient(
            colors: dark
                ? [Color(red: 0.14, green: 0.22, blue: 0.36), Color(red: 0.09, green: 0.12, blue: 0.20), Color(red: 0.20, green: 0.16, blue: 0.28)]
                : [Color(red: 0.72, green: 0.83, blue: 0.96), Color(red: 0.88, green: 0.91, blue: 0.96), Color(red: 0.95, green: 0.88, blue: 0.85)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let renderer = ImageRenderer(
            content: ZStack {
                wallpaper
                view
                    .environment(\.colorScheme, scheme)
                    .environment(\.isPreviewRender, true)
                    .padding(16)
            }
        )
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            fputs("Failed to render \(url.lastPathComponent)\n", stderr)
            return
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            fputs("Failed to encode PNG for \(url.lastPathComponent)\n", stderr)
            return
        }
        do {
            try pngData.write(to: url)
            print("Rendered \(url.path)")
        } catch {
            fputs("Failed to write \(url.path): \(error)\n", stderr)
        }
    }
}

@MainActor
private func runPreviewRender(outputDir: String) {
    let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
    try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

    // Use a temporary helper to configure state cleanly without touching user defaults unexpectedly
    let defaults = UserDefaults.standard
    let backupKeys = ["ui.collapsed", "ui.sizePreset", "ui.layoutMode", "ui.activeTab", "ui.railSection", "ui.panelOpacity"]
    var backup: [String: Any?] = [:]
    for key in backupKeys {
        backup[key] = defaults.object(forKey: key)
    }
    defer {
        for (key, value) in backup {
            if let value {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }

    func makeScene(
        mode: DesignTokens.LayoutMode,
        preset: DesignTokens.SizePreset,
        collapsed: Bool = false,
        granted: Bool = true,
        tab: ShortcutTab = .ai,
        railSection: RailSection = .core,
        armCommand: Bool = false,
        lockShift: Bool = false,
        feedback: String? = nil,
        opacity: Double = DesignTokens.OpacityPreset.defaultValue,
        showOpacityBar: Bool = false,
        role: PanelRole = .primary
    ) -> KeyBarView {
        let state = KeyBarState()
        state.layoutMode = mode
        state.sizePreset = preset
        state.isCollapsed = collapsed
        state.isAccessibilityGranted = granted
        state.activeTab = tab
        state.activeRailSection = railSection
        state.feedbackText = feedback
        state.panelOpacity = opacity
        state.showOpacityBar = showOpacityBar
        let mod = ModifierManager()
        if armCommand {
            mod.setVisualStateForPreview(.armed, for: .command)
        }
        if lockShift {
            mod.setVisualStateForPreview(.locked, for: .shift)
        }
        return KeyBarView(state: state, modifierManager: mod, role: role, maxHeightOverride: 1020)
    }

    renderPreview(
        makeScene(mode: .panel, preset: .standard, granted: true, tab: .ai, armCommand: true, feedback: "已截屏贴图"),
        dark: true,
        to: dirURL.appendingPathComponent("panel-dark.png")
    )
    renderPreview(
        makeScene(mode: .panel, preset: .standard, granted: true, tab: .ai, opacity: 0.55, showOpacityBar: true),
        dark: true,
        to: dirURL.appendingPathComponent("panel-opacity-dark.png")
    )
    renderPreview(
        makeScene(mode: .panel, preset: .large, granted: true, tab: .ai),
        dark: false,
        to: dirURL.appendingPathComponent("panel-light.png")
    )
    renderPreview(
        makeScene(mode: .singleRail, preset: .standard, granted: true, railSection: .ai, armCommand: true),
        dark: true,
        to: dirURL.appendingPathComponent("single-rail-standard-dark.png")
    )
    renderPreview(
        makeScene(mode: .singleRail, preset: .large, granted: true, railSection: .core),
        dark: false,
        to: dirURL.appendingPathComponent("single-rail-large-light.png")
    )
    renderPreview(
        makeScene(mode: .singleRail, preset: .standard, granted: false, railSection: .window, lockShift: true),
        dark: true,
        to: dirURL.appendingPathComponent("single-rail-warning-dark.png")
    )
    renderPreview(
        makeScene(mode: .dualRail, preset: .standard, granted: true, armCommand: true, role: .dualLeft),
        dark: true,
        to: dirURL.appendingPathComponent("dual-left-standard-dark.png")
    )
    renderPreview(
        makeScene(mode: .dualRail, preset: .standard, granted: true, tab: .ai, role: .primary),
        dark: true,
        to: dirURL.appendingPathComponent("dual-right-standard-dark.png")
    )
    renderPreview(
        makeScene(mode: .dualRail, preset: .large, granted: true, role: .dualLeft),
        dark: false,
        to: dirURL.appendingPathComponent("dual-left-large-light.png")
    )
    renderPreview(
        makeScene(mode: .dualRail, preset: .large, granted: true, tab: .window, role: .primary),
        dark: false,
        to: dirURL.appendingPathComponent("dual-right-large-light.png")
    )
    renderPreview(
        makeScene(mode: .panel, preset: .standard, collapsed: true, granted: true, armCommand: true),
        dark: true,
        to: dirURL.appendingPathComponent("capsule-dark.png")
    )
    renderPreview(
        makeScene(mode: .panel, preset: .standard, collapsed: true, granted: true),
        dark: false,
        to: dirURL.appendingPathComponent("capsule-light.png")
    )
}

@MainActor
private func runSnapSelfTests() -> Bool {
    let visible = NSRect(x: 0, y: 0, width: 1920, height: 1080)
    var failures: [String] = []

    func check(_ name: String, _ condition: Bool, _ detail: String = "") {
        if !condition {
            failures.append("FAIL [\(name)]: \(detail)")
        }
    }

    // 1. Left edge snap
    let left = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 30, y: 300, width: 76, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("left-x", left.frame.origin.x == 8, "got \(left.frame.origin.x)")
    check("left-y", left.frame.origin.y == 300, "got \(left.frame.origin.y)")
    check("left-anchor", left.anchor == .topLeft, "got \(left.anchor)")
    check("left-didSnap", left.didSnap, "expected true")
    check("left-label", left.feedbackText == "靠左吸附", "got \(String(describing: left.feedbackText))")

    // 2. Right edge snap
    let right = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 1800, y: 300, width: 76, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("right-x", right.frame.origin.x == 1836, "got \(right.frame.origin.x)")
    check("right-anchor", right.anchor == .topRight, "got \(right.anchor)")
    check("right-didSnap", right.didSnap, "expected true")
    check("right-label", right.feedbackText == "靠右吸附", "got \(String(describing: right.feedbackText))")

    // 3. Top edge snap
    let top = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 800, y: 650, width: 336, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("top-y", top.frame.origin.y == 672, "got \(top.frame.origin.y)")
    check("top-didSnap", top.didSnap, "expected true")
    check("top-label", top.feedbackText == "靠顶吸附", "got \(String(describing: top.feedbackText))")

    // 4. Bottom edge snap
    let bottom = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 800, y: 30, width: 336, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("bottom-y", bottom.frame.origin.y == 8, "got \(bottom.frame.origin.y)")
    check("bottom-didSnap", bottom.didSnap, "expected true")
    check("bottom-label", bottom.feedbackText == "靠底吸附", "got \(String(describing: bottom.feedbackText))")

    // 5. Top-left corner snap
    let corner = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 30, y: 650, width: 76, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("corner-x", corner.frame.origin.x == 8, "got \(corner.frame.origin.x)")
    check("corner-y", corner.frame.origin.y == 672, "got \(corner.frame.origin.y)")
    check("corner-anchor", corner.anchor == .topLeft, "got \(corner.anchor)")
    check("corner-didSnap", corner.didSnap, "expected true")
    check("corner-label", corner.feedbackText == "贴角吸附", "got \(String(describing: corner.feedbackText))")

    // 6. Center drop (no snap)
    let center = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 800, y: 400, width: 336, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("center-x", center.frame.origin.x == 800, "got \(center.frame.origin.x)")
    check("center-y", center.frame.origin.y == 400, "got \(center.frame.origin.y)")
    check("center-didSnap", !center.didSnap, "expected false")
    check("center-label", center.feedbackText == nil, "got \(String(describing: center.feedbackText))")

    // 7. Disabled snap near left edge
    let disabled = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: 30, y: 300, width: 76, height: 400),
        visible: visible,
        autoEdgeSnap: false
    )
    check("disabled-x", disabled.frame.origin.x == 30, "got \(disabled.frame.origin.x)")
    check("disabled-didSnap", !disabled.didSnap, "expected false")

    // 8. Out-of-bounds clamp
    let clamped = NonActivatingPanel.computeSnappedFrame(
        desired: NSRect(x: -200, y: 2000, width: 76, height: 400),
        visible: visible,
        autoEdgeSnap: true
    )
    check("clamped-x", clamped.frame.origin.x == 8, "got \(clamped.frame.origin.x)")
    check("clamped-y", clamped.frame.origin.y == 672, "got \(clamped.frame.origin.y)")

    if failures.isEmpty {
        print("ALL SNAP TESTS PASSED")
        return true
    }
    for msg in failures {
        fputs("\(msg)\n", stderr)
    }
    return false
}

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if args.contains("--test-snap") {
        exit(runSnapSelfTests() ? 0 : 1)
    }
    if let idx = args.firstIndex(of: "--render-previews"), idx + 1 < args.count {
        runPreviewRender(outputDir: args[idx + 1])
        exit(0)
    }

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
