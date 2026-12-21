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
        let renderer = ImageRenderer(
            content: view
                .environment(\.colorScheme, scheme)
                .padding(12)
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
    let backupKeys = ["ui.collapsed", "ui.sizePreset", "ui.layoutMode", "ui.activeTab", "ui.railSection"]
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

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if let idx = args.firstIndex(of: "--render-previews"), idx + 1 < args.count {
        runPreviewRender(outputDir: args[idx + 1])
        exit(0)
    }

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
