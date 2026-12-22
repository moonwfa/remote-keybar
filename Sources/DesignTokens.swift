import AppKit
import SwiftUI

private struct GlassOpacityKey: EnvironmentKey {
    static let defaultValue: Double = DesignTokens.OpacityPreset.defaultValue
}

private struct IsPreviewRenderKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var glassOpacity: Double {
        get { self[GlassOpacityKey.self] }
        set { self[GlassOpacityKey.self] = newValue }
    }

    var isPreviewRender: Bool {
        get { self[IsPreviewRenderKey.self] }
        set { self[IsPreviewRenderKey.self] = newValue }
    }
}

struct FrostedGlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.isEmphasized = false
    }
}

struct GlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let opacity: Double

    @Environment(\.isPreviewRender) private var isPreviewRender

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let clamped = DesignTokens.clampedOpacity(opacity)

        content
            .background {
                if isPreviewRender {
                    shape.fill(DesignTokens.glassPreviewFallback(opacity: clamped))
                } else {
                    ZStack {
                        FrostedGlassBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                            .clipShape(shape)
                        shape.fill(DesignTokens.glassPanelTint(opacity: clamped))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(DesignTokens.glassBorderStrong(opacity: clamped), lineWidth: 1)
            )
    }
}

enum DesignTokens {
    enum OpacityPreset {
        static let minValue: Double = 0.30
        static let maxValue: Double = 1.00
        static let defaultValue: Double = 0.70
        static let allPresets: [Double] = [0.35, 0.55, 0.70, 0.85, 1.00]
        static let cyclePresets: [Double] = [0.40, 0.55, 0.70, 0.85, 1.00]

        static func menuTitle(for value: Double) -> String {
            let pct = Int(round(value * 100))
            switch pct {
            case 35: return "35%（极简透视）"
            case 55: return "55%（轻盈毛玻璃）"
            case 70: return "70%（默认毛玻璃）"
            case 85: return "85%（清晰毛玻璃）"
            case 100: return "100%（浓郁毛玻璃）"
            default: return "\(pct)%"
            }
        }
    }

    static func clampedOpacity(_ value: Double) -> Double {
        min(OpacityPreset.maxValue, max(OpacityPreset.minValue, value))
    }

    private static func dynamicColor(light: UInt32, dark: UInt32, alpha: CGFloat = 1.0) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let hex = isDark ? dark : light
                let r = CGFloat((hex >> 16) & 0xFF) / 255.0
                let g = CGFloat((hex >> 8) & 0xFF) / 255.0
                let b = CGFloat(hex & 0xFF) / 255.0
                return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
            }
        )
    }

    private static func dynamicColor(
        light: UInt32,
        lightAlpha: CGFloat,
        dark: UInt32,
        darkAlpha: CGFloat
    ) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let hex = isDark ? dark : light
                let alpha = isDark ? darkAlpha : lightAlpha
                let r = CGFloat((hex >> 16) & 0xFF) / 255.0
                let g = CGFloat((hex >> 8) & 0xFF) / 255.0
                let b = CGFloat(hex & 0xFF) / 255.0
                return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
            }
        )
    }

    // Glass Surfaces (Frosted macOS Control Center style)
    static func glassPanelTint(opacity: Double) -> Color {
        let op = clampedOpacity(opacity)
        return dynamicColor(
            light: 0xFFFFFF,
            lightAlpha: 0.18 + 0.14 * op,
            dark: 0x14171F,
            darkAlpha: 0.16 + 0.22 * op
        )
    }

    static func glassPreviewFallback(opacity: Double) -> Color {
        let op = clampedOpacity(opacity)
        return dynamicColor(
            light: 0xF2F4F8,
            lightAlpha: 0.58 + 0.30 * op,
            dark: 0x181C26,
            darkAlpha: 0.58 + 0.30 * op
        )
    }

    static func glassGroupSurface(opacity: Double) -> Color {
        dynamicColor(
            light: 0x0F172A,
            lightAlpha: 0.06,
            dark: 0x000000,
            darkAlpha: 0.24
        )
    }

    static func glassKeySurface(opacity: Double) -> Color {
        let op = clampedOpacity(opacity)
        return dynamicColor(
            light: 0xFFFFFF,
            lightAlpha: max(0.28, op * 0.74),
            dark: 0xFFFFFF,
            darkAlpha: max(0.08, op * 0.17)
        )
    }

    static func glassKeyHover(opacity: Double) -> Color {
        let op = clampedOpacity(opacity)
        return dynamicColor(
            light: 0xFFFFFF,
            lightAlpha: max(0.42, op * 0.90),
            dark: 0xFFFFFF,
            darkAlpha: max(0.14, op * 0.26)
        )
    }

    static func glassKeyPressed(opacity: Double) -> Color {
        let op = clampedOpacity(opacity)
        return dynamicColor(
            light: 0xDCE6F7,
            lightAlpha: max(0.45, op * 0.82),
            dark: 0xFFFFFF,
            darkAlpha: max(0.22, op * 0.36)
        )
    }

    static func glassBorderSubtle(opacity: Double) -> Color {
        dynamicColor(
            light: 0x0F172A,
            lightAlpha: 0.11,
            dark: 0xFFFFFF,
            darkAlpha: 0.13
        )
    }

    static func glassBorderStrong(opacity: Double) -> Color {
        dynamicColor(
            light: 0x0F172A,
            lightAlpha: 0.18,
            dark: 0xFFFFFF,
            darkAlpha: 0.22
        )
    }

    // Legacy static surfaces (kept for reference / semantic compatibility)
    static let panelSurface = dynamicColor(light: 0xF7F8FA, dark: 0x14171F, alpha: 0.96)
    static let groupSurface = dynamicColor(light: 0xECEFF4, dark: 0x1A1E28, alpha: 0.9)
    static let keySurface = dynamicColor(light: 0xFFFFFF, dark: 0x1F2430, alpha: 1.0)
    static let keyPressed = dynamicColor(light: 0xE5EAF2, dark: 0x2B3345, alpha: 1.0)
    static let keyHover = dynamicColor(light: 0xEEF2F7, dark: 0x262D3D, alpha: 1.0)

    // Borders
    static let borderSubtle = dynamicColor(light: 0xD8DDE6, dark: 0x2B3140, alpha: 1.0)
    static let borderStrong = dynamicColor(light: 0xC3CAD6, dark: 0x3A4256, alpha: 1.0)

    // Text
    static let textPrimary = dynamicColor(light: 0x111827, dark: 0xF3F4F6)
    static let textSecondary = dynamicColor(light: 0x4B5563, dark: 0xCBD5E1)
    static let textMuted = dynamicColor(light: 0x6B7280, dark: 0x94A3B8)

    // Single Brand Accent
    static let accent = dynamicColor(light: 0x2563EB, dark: 0x60A5FA)
    static let accentSoft = dynamicColor(light: 0x2563EB, dark: 0x60A5FA, alpha: 0.14)
    static let accentBorder = dynamicColor(light: 0x2563EB, dark: 0x60A5FA, alpha: 0.45)

    // Semantic Colors (real status only)
    static let success = dynamicColor(light: 0x16A34A, dark: 0x4ADE80)
    static let warning = dynamicColor(light: 0xD97706, dark: 0xFBBF24)
    static let warningSoft = dynamicColor(light: 0xD97706, dark: 0xFBBF24, alpha: 0.14)
    static let warningForeground = dynamicColor(light: 0xFFFFFF, dark: 0x14171F)
    static let danger = dynamicColor(light: 0xDC2626, dark: 0xF87171)

    // 3 radii max
    enum Radius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 8
        static let large: CGFloat = 12
    }

    // 4pt spacing scale
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
    }

    enum LayoutMode: String, CaseIterable, Identifiable {
        case panel
        case singleRail
        case dualRail

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .panel: return "大面板"
            case .singleRail: return "单竖条"
            case .dualRail: return "双竖条"
            }
        }

        var menuTitle: String {
            switch self {
            case .panel: return "大面板（电脑推荐）"
            case .singleRail: return "单竖条（小屏紧凑）"
            case .dualRail: return "双竖条（左右分栏 · 手机推荐）"
            }
        }

        var symbol: String {
            switch self {
            case .panel: return "square.grid.2x2"
            case .singleRail: return "sidebar.right"
            case .dualRail: return "rectangle.split.3x1"
            }
        }
    }

    enum SizePreset: String, CaseIterable {
        case standard
        case large

        var panelWidth: CGFloat {
            switch self {
            case .standard: return 336
            case .large: return 396
            }
        }

        var keyHeight: CGFloat {
            switch self {
            case .standard: return 38
            case .large: return 48
            }
        }

        var modifierHeight: CGFloat {
            switch self {
            case .standard: return 32
            case .large: return 40
            }
        }

        var labelFont: Font {
            switch self {
            case .standard: return .system(size: 12, weight: .medium)
            case .large: return .system(size: 14, weight: .semibold)
            }
        }

        var hintFont: Font {
            switch self {
            case .standard: return .system(size: 10.5, weight: .regular, design: .monospaced)
            case .large: return .system(size: 11.5, weight: .regular, design: .monospaced)
            }
        }

        var tabFont: Font {
            switch self {
            case .standard: return .system(size: 11.5, weight: .medium)
            case .large: return .system(size: 13, weight: .medium)
            }
        }

        // Rail-specific tokens (singleRail & dualRail)
        var railWidth: CGFloat {
            switch self {
            case .standard: return 76
            case .large: return 98
            }
        }

        var railKeyHeight: CGFloat {
            switch self {
            case .standard: return 34
            case .large: return 44
            }
        }

        var railModifierHeight: CGFloat {
            switch self {
            case .standard: return 26
            case .large: return 34
            }
        }

        var railLabelFont: Font {
            switch self {
            case .standard: return .system(size: 11, weight: .medium)
            case .large: return .system(size: 13, weight: .semibold)
            }
        }

        var railHintFont: Font {
            switch self {
            case .standard: return .system(size: 9.5, weight: .regular, design: .monospaced)
            case .large: return .system(size: 10.5, weight: .regular, design: .monospaced)
            }
        }

        var railIconSize: CGFloat {
            switch self {
            case .standard: return 10
            case .large: return 11.5
            }
        }

        var railSpacing: CGFloat { 4 }

        var displayName: String {
            switch self {
            case .standard: return "标准"
            case .large: return "大按钮"
            }
        }
    }
}
