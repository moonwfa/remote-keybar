import AppKit
import SwiftUI

enum DesignTokens {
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

    // Surfaces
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
