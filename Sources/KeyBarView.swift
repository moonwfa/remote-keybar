import AppKit
import Combine
import SwiftUI

enum PanelRole {
    case primary
    case dualLeft
}

@MainActor
final class KeyBarState: ObservableObject {
    private static let collapsedKey = "ui.collapsed"
    private static let sizePresetKey = "ui.sizePreset"
    private static let activeTabKey = "ui.activeTab"
    private static let layoutModeKey = "ui.layoutMode"
    private static let railSectionKey = "ui.railSection"
    private static let panelOpacityKey = "ui.panelOpacity"
    private static let autoEdgeSnapKey = "ui.autoEdgeSnap"
    static let defaultOpacity: Double = DesignTokens.OpacityPreset.defaultValue

    @Published var isCollapsed: Bool {
        didSet {
            UserDefaults.standard.set(isCollapsed, forKey: Self.collapsedKey)
            onLayoutChange?()
        }
    }

    @Published var sizePreset: DesignTokens.SizePreset {
        didSet {
            UserDefaults.standard.set(sizePreset.rawValue, forKey: Self.sizePresetKey)
            onLayoutChange?()
        }
    }

    @Published var layoutMode: DesignTokens.LayoutMode {
        didSet {
            UserDefaults.standard.set(layoutMode.rawValue, forKey: Self.layoutModeKey)
            onLayoutModeChange?()
        }
    }

    @Published var activeTab: ShortcutTab {
        didSet {
            UserDefaults.standard.set(activeTab.rawValue, forKey: Self.activeTabKey)
        }
    }

    @Published var activeRailSection: RailSection {
        didSet {
            UserDefaults.standard.set(activeRailSection.rawValue, forKey: Self.railSectionKey)
        }
    }

    @Published var isAccessibilityGranted: Bool = KeySynthesizer.isAccessibilityGranted()
    @Published var feedbackText: String?

    @Published var panelOpacity: Double {
        didSet {
            let clamped = DesignTokens.clampedOpacity(panelOpacity)
            if abs(clamped - panelOpacity) > 0.0001 {
                panelOpacity = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.panelOpacityKey)
            onOpacityChange?(clamped)
        }
    }

    @Published var autoEdgeSnap: Bool {
        didSet {
            UserDefaults.standard.set(autoEdgeSnap, forKey: Self.autoEdgeSnapKey)
            onAutoEdgeSnapChange?(autoEdgeSnap)
        }
    }

    @Published var showOpacityBar: Bool = false {
        didSet {
            onLayoutChange?()
        }
    }

    var onLayoutChange: (() -> Void)?
    var onLayoutModeChange: (() -> Void)?
    var onOpacityChange: ((Double) -> Void)?
    var onAutoEdgeSnapChange: ((Bool) -> Void)?
    var panelFramesProvider: (() -> [NSRect])?
    var maxPanelHeightProvider: (() -> CGFloat)?
    var onHidePanel: (() -> Void)?
    var onShowPanel: (() -> Void)?

    private var feedbackClearWork: DispatchWorkItem?
    private var isCapturingScreen = false

    init() {
        self.isCollapsed = UserDefaults.standard.bool(forKey: Self.collapsedKey)
        if let rawPreset = UserDefaults.standard.string(forKey: Self.sizePresetKey),
           let preset = DesignTokens.SizePreset(rawValue: rawPreset) {
            self.sizePreset = preset
        } else {
            self.sizePreset = .standard
        }
        if let rawMode = UserDefaults.standard.string(forKey: Self.layoutModeKey),
           let mode = DesignTokens.LayoutMode(rawValue: rawMode) {
            self.layoutMode = mode
        } else {
            self.layoutMode = .panel
        }
        if let rawTab = UserDefaults.standard.string(forKey: Self.activeTabKey),
           let tab = ShortcutTab(rawValue: rawTab) {
            self.activeTab = tab
        } else {
            self.activeTab = .ai
        }
        if let rawSection = UserDefaults.standard.string(forKey: Self.railSectionKey),
           let section = RailSection(rawValue: rawSection) {
            self.activeRailSection = section
        } else {
            self.activeRailSection = .core
        }
        if UserDefaults.standard.object(forKey: Self.panelOpacityKey) != nil {
            self.panelOpacity = DesignTokens.clampedOpacity(UserDefaults.standard.double(forKey: Self.panelOpacityKey))
        } else {
            self.panelOpacity = Self.defaultOpacity
        }
        if UserDefaults.standard.object(forKey: Self.autoEdgeSnapKey) != nil {
            self.autoEdgeSnap = UserDefaults.standard.bool(forKey: Self.autoEdgeSnapKey)
        } else {
            self.autoEdgeSnap = true
        }
    }

    func setOpacity(_ value: Double, showToast: Bool = false) {
        let clamped = DesignTokens.clampedOpacity((value * 100).rounded() / 100)
        panelOpacity = clamped
        if showToast {
            showFeedback("透明 \(Int(round(clamped * 100)))%")
        }
    }

    func cycleOpacityPreset() {
        let presets = DesignTokens.OpacityPreset.cyclePresets
        if let next = presets.first(where: { $0 > panelOpacity + 0.03 }) {
            setOpacity(next, showToast: true)
        } else {
            setOpacity(presets[0], showToast: true)
        }
    }

    func showFeedback(_ text: String) {
        feedbackClearWork?.cancel()
        withAnimation(.easeOut(duration: 0.12)) {
            feedbackText = text
        }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                withAnimation(.easeOut(duration: 0.2)) {
                    self?.feedbackText = nil
                }
            }
        }
        feedbackClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    func trigger(_ item: ShortcutItem, modifierManager: ModifierManager) {
        switch item.action {
        case .key(let keyCode, let baseFlags):
            if !KeySynthesizer.isAccessibilityGranted() {
                isAccessibilityGranted = false
                showFeedback("需授权辅助功能")
                return
            }
            let combinedFlags = baseFlags.union(modifierManager.activeFlags)
            KeySynthesizer.sendKey(keyCode: CGKeyCode(keyCode), flags: combinedFlags)
            let label = item.hint.isEmpty ? item.title : item.hint
            showFeedback("已发 \(label)")
            modifierManager.consumeArmedModifiersAfterPanelKey()

        case .smartScroll(let up):
            if !KeySynthesizer.isAccessibilityGranted() {
                isAccessibilityGranted = false
                showFeedback("需授权辅助功能")
                return
            }
            KeySynthesizer.smartScroll(up: up, excludePanelFrames: panelFramesProvider?() ?? [])
            showFeedback(up ? "已上翻" : "已下翻")

        case .cycleInputSource:
            KeySynthesizer.cycleInputSource()
            showFeedback("已切输入法")

        case .openWeChat:
            KeySynthesizer.openWeChat()
            showFeedback("打开微信")

        case .openAntigravity:
            KeySynthesizer.openAntigravity()
            showFeedback("打开反重力")

        case .openDownloads:
            KeySynthesizer.openDownloads()
            showFeedback("打开下载")

        case .captureFullScreenAndPaste:
            guard !isCapturingScreen else { return }
            if !KeySynthesizer.isAccessibilityGranted() {
                isAccessibilityGranted = false
                showFeedback("需授权辅助功能")
                return
            }
            isCapturingScreen = true
            modifierManager.consumeArmedModifiersAfterPanelKey()
            KeySynthesizer.captureFullScreenAndPaste(
                beforeHide: { [weak self] in
                    self?.onHidePanel?()
                },
                afterCaptureShow: { [weak self] in
                    self?.onShowPanel?()
                },
                completion: { [weak self] _, message in
                    self?.isCapturingScreen = false
                    self?.showFeedback(message)
                }
            )
        }
    }

    func switchLayoutMode(_ mode: DesignTokens.LayoutMode) {
        guard layoutMode != mode else { return }
        layoutMode = mode
        if isCollapsed {
            isCollapsed = false
        }
        showFeedback("已切\(mode.displayName)")
    }

    func railKeysHeight(count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return CGFloat(count) * sizePreset.railKeyHeight + CGFloat(count - 1) * sizePreset.railSpacing
    }

    func singleRailChromeHeight(hasActiveModifierBanner: Bool) -> CGFloat {
        let isLarge = sizePreset == .large
        let padding: CGFloat = 16
        let header: CGFloat = isLarge ? 30 : 26
        let modeSwitcher: CGFloat = isLarge ? 26 : 22
        let controls: CGFloat = isLarge ? 26 : 22
        let banner: CGFloat = isAccessibilityGranted ? 0 : (isLarge ? 28 : 24) + 5
        let modGrid: CGFloat = sizePreset.railModifierHeight * 2 + 4
        let modClear: CGFloat = hasActiveModifierBanner ? (isLarge ? 20 : 18) + 4 : 0
        let sectionTabs: CGFloat = (isLarge ? 26 : 22) * 2 + 3 + 6
        let gaps: CGFloat = 5 * 5
        return padding + header + modeSwitcher + controls + banner + modGrid + modClear + sectionTabs + gaps
    }

    func dualLeftChromeHeight(hasActiveModifierBanner: Bool) -> CGFloat {
        let isLarge = sizePreset == .large
        let padding: CGFloat = 16
        let header: CGFloat = isLarge ? 30 : 26
        let modeSwitcher: CGFloat = isLarge ? 26 : 22
        let banner: CGFloat = isAccessibilityGranted ? 0 : (isLarge ? 28 : 24) + 5
        let modGrid: CGFloat = sizePreset.railModifierHeight * 2 + 4
        let modClear: CGFloat = hasActiveModifierBanner ? (isLarge ? 20 : 18) + 4 : 0
        let gaps: CGFloat = 5 * 4
        return padding + header + modeSwitcher + banner + modGrid + modClear + gaps
    }

    func dualRightChromeHeight() -> CGFloat {
        let isLarge = sizePreset == .large
        let padding: CGFloat = 16
        let header: CGFloat = isLarge ? 30 : 26
        let controls: CGFloat = isLarge ? 26 : 22
        let tabs: CGFloat = (isLarge ? 26 : 22) + 6
        let gaps: CGFloat = 5 * 3
        return padding + header + controls + tabs + gaps
    }

    func preferredPrimarySize(hasActiveModifierBanner: Bool, maxHeight: CGFloat? = nil) -> NSSize {
        if isCollapsed {
            let width: CGFloat = hasActiveModifierBanner ? 178 : 136
            return NSSize(width: width, height: 38)
        }

        let effectiveMax = maxHeight ?? maxPanelHeightProvider?() ?? 900

        switch layoutMode {
        case .panel:
            let width = sizePreset.panelWidth
            let padding: CGFloat = 12 * 2
            let headerHeight: CGFloat = 28
            let opacityBarHeight: CGFloat = showOpacityBar ? 34 : 0
            let bannerHeight: CGFloat = isAccessibilityGranted ? 0 : (sizePreset == .large ? 44 : 40) + 8
            let modifierHeight = sizePreset.modifierHeight
            let modifierHintHeight: CGFloat = hasActiveModifierBanner ? 24 : 0
            let coreHeight = sizePreset.keyHeight * 2 + 6
            let pagingHeight = sizePreset.keyHeight
            let dividerAndLabels: CGFloat = 1 + 8 + 8
            let tabBarHeight: CGFloat = sizePreset == .large ? 32 : 28
            let tabGridHeight = sizePreset.keyHeight * 3 + 6 * 2
            let verticalGaps: CGFloat = 8 + 8 + 6 + 8 + 8 + 8 + (showOpacityBar ? 8 : 0) + (hasActiveModifierBanner ? 4 : 0)

            let totalHeight = padding
                + headerHeight
                + opacityBarHeight
                + bannerHeight
                + modifierHeight
                + modifierHintHeight
                + coreHeight
                + pagingHeight
                + dividerAndLabels
                + tabBarHeight
                + tabGridHeight
                + verticalGaps

            return NSSize(width: width, height: ceil(totalHeight))

        case .singleRail:
            let total = singleRailChromeHeight(hasActiveModifierBanner: hasActiveModifierBanner) + railKeysHeight(count: 12)
            return NSSize(width: sizePreset.railWidth, height: ceil(min(total, effectiveMax)))

        case .dualRail:
            let total = dualRightChromeHeight() + railKeysHeight(count: 12)
            return NSSize(width: sizePreset.railWidth, height: ceil(min(total, effectiveMax)))
        }
    }

    func preferredDualLeftSize(hasActiveModifierBanner: Bool, maxHeight: CGFloat? = nil) -> NSSize {
        let effectiveMax = maxHeight ?? maxPanelHeightProvider?() ?? 900
        let contentKeysHeight = railKeysHeight(count: ShortcutConfig.coreEdit.count)
            + 9 // divider + spacing
            + railKeysHeight(count: ShortcutConfig.quickPaging.count)
        let total = dualLeftChromeHeight(hasActiveModifierBanner: hasActiveModifierBanner) + contentKeysHeight
        return NSSize(width: sizePreset.railWidth, height: ceil(min(total, effectiveMax)))
    }
}

struct KeyBarView: View {
    @ObservedObject var state: KeyBarState
    @ObservedObject var modifierManager: ModifierManager
    var role: PanelRole = .primary
    var maxHeightOverride: CGFloat? = nil

    private var effectiveMaxHeight: CGFloat {
        maxHeightOverride ?? state.maxPanelHeightProvider?() ?? 900
    }

    @Environment(\.glassOpacity) private var ignoredGlassOpacity

    var body: some View {
        Group {
            if role == .dualLeft {
                dualLeftRailView
            } else if state.isCollapsed {
                collapsedCapsule
            } else {
                switch state.layoutMode {
                case .panel:
                    expandedPanel
                case .singleRail:
                    singleRailView
                case .dualRail:
                    dualRightRailView
                }
            }
        }
        .environment(\.glassOpacity, state.panelOpacity)
        .onChange(of: state.isAccessibilityGranted) { _, _ in
            state.onLayoutChange?()
        }
        .onChange(of: modifierManager.hasAnyActive) { _, _ in
            state.onLayoutChange?()
        }
    }

    // MARK: - Collapsed Capsule
    private var collapsedCapsule: some View {
        HStack(spacing: 6) {
            DragGripDots()

            Circle()
                .fill(state.isAccessibilityGranted ? DesignTokens.success : DesignTokens.warning)
                .frame(width: 7, height: 7)

            Image(systemName: "command")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(DesignTokens.textPrimary)

            if modifierManager.hasAnyActive {
                Text(modifierManager.activeSymbolsText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(DesignTokens.accent)
                    .lineLimit(1)
            } else {
                Text("快捷键")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DesignTokens.textPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(DesignTokens.textMuted)
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .modifier(GlassPanelModifier(cornerRadius: DesignTokens.Radius.large, opacity: state.panelOpacity))
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous))
        .overlay {
            WindowDragOverlay(onTap: {
                state.isCollapsed = false
            })
        }
        .help("点击展开，拖动移动并自动吸附边缘")
    }

    // MARK: - Mode 1: Expanded Panel (4-column)
    private var expandedPanel: some View {
        let preset = state.sizePreset

        return VStack(alignment: .leading, spacing: 8) {
            headerBar

            if state.showOpacityBar {
                GlassOpacityControl(opacity: Binding(
                    get: { state.panelOpacity },
                    set: { state.setOpacity($0, showToast: false) }
                ))
            }

            if !state.isAccessibilityGranted {
                accessibilityBanner
            }

            modifierSection(preset: preset)

            gridSection(items: ShortcutConfig.coreEdit, preset: preset)

            gridSection(items: ShortcutConfig.quickPaging, preset: preset)

            Rectangle()
                .fill(DesignTokens.glassBorderSubtle(opacity: state.panelOpacity))
                .frame(height: 1)
                .padding(.vertical, 2)

            tabBar(preset: preset)

            gridSection(items: ShortcutConfig.items(for: state.activeTab), preset: preset)
        }
        .padding(12)
        .frame(width: preset.panelWidth, alignment: .topLeading)
        .modifier(GlassPanelModifier(cornerRadius: DesignTokens.Radius.large, opacity: state.panelOpacity))
    }

    // MARK: - Mode 2: Single Rail (1-column edge strip)
    private var singleRailView: some View {
        let preset = state.sizePreset
        let isLarge = preset == .large
        let items = ShortcutConfig.items(for: state.activeRailSection)
        let chromeHeight = state.singleRailChromeHeight(hasActiveModifierBanner: modifierManager.hasAnyActive)
        let keysNaturalHeight = state.railKeysHeight(count: items.count)
        let needsScroll = chromeHeight + keysNaturalHeight > effectiveMaxHeight
        let scrollLimit = max(120, effectiveMaxHeight - chromeHeight)

        return VStack(spacing: 5) {
            railHeader(title: "单竖条", showStatusDot: true)

            LayoutModeSwitcher(current: state.layoutMode, compact: true, isLarge: isLarge) { mode in
                state.switchLayoutMode(mode)
            }

            railControlsRow(isLarge: isLarge)

            if !state.isAccessibilityGranted {
                CompactAccessibilityButton(isLarge: isLarge) {
                    KeySynthesizer.requestAccessibilityPrompt()
                }
            }

            CompactModifierGrid(
                modifierManager: modifierManager,
                isLarge: isLarge,
                onFeedback: { state.showFeedback($0) }
            )

            railSectionTabs(isLarge: isLarge)

            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    railKeyColumn(items: items, preset: preset)
                }
                .frame(height: scrollLimit)
            } else {
                railKeyColumn(items: items, preset: preset)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .frame(width: preset.railWidth, alignment: .top)
        .modifier(GlassPanelModifier(cornerRadius: DesignTokens.Radius.large, opacity: state.panelOpacity))
    }

    // MARK: - Mode 3A: Dual Rail Left (Persistent Core)
    private var dualLeftRailView: some View {
        let preset = state.sizePreset
        let isLarge = preset == .large
        let chromeHeight = state.dualLeftChromeHeight(hasActiveModifierBanner: modifierManager.hasAnyActive)
        let keysNaturalHeight = state.railKeysHeight(count: ShortcutConfig.coreEdit.count)
            + 9
            + state.railKeysHeight(count: ShortcutConfig.quickPaging.count)
        let needsScroll = chromeHeight + keysNaturalHeight > effectiveMaxHeight
        let scrollLimit = max(120, effectiveMaxHeight - chromeHeight)

        let dualLeftKeys = VStack(spacing: preset.railSpacing) {
            ForEach(ShortcutConfig.coreEdit) { item in
                KeyButtonView(item: item, preset: preset, isRail: true) {
                    state.trigger(item, modifierManager: modifierManager)
                }
            }

            Rectangle()
                .fill(DesignTokens.glassBorderSubtle(opacity: state.panelOpacity))
                .frame(height: 1)
                .padding(.vertical, 2)

            ForEach(ShortcutConfig.quickPaging) { item in
                KeyButtonView(item: item, preset: preset, isRail: true) {
                    state.trigger(item, modifierManager: modifierManager)
                }
            }
        }

        return VStack(spacing: 5) {
            railHeader(title: "左·基础", showStatusDot: true)

            LayoutModeSwitcher(current: state.layoutMode, compact: true, isLarge: isLarge) { mode in
                state.switchLayoutMode(mode)
            }

            if !state.isAccessibilityGranted {
                CompactAccessibilityButton(isLarge: isLarge) {
                    KeySynthesizer.requestAccessibilityPrompt()
                }
            }

            CompactModifierGrid(
                modifierManager: modifierManager,
                isLarge: isLarge,
                onFeedback: { state.showFeedback($0) }
            )

            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    dualLeftKeys
                }
                .frame(height: scrollLimit)
            } else {
                dualLeftKeys
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .frame(width: preset.railWidth, alignment: .top)
        .modifier(GlassPanelModifier(cornerRadius: DesignTokens.Radius.large, opacity: state.panelOpacity))
    }

    // MARK: - Mode 3B: Dual Rail Right (Context Functions)
    private var dualRightRailView: some View {
        let preset = state.sizePreset
        let isLarge = preset == .large
        let items = ShortcutConfig.items(for: state.activeTab)
        let chromeHeight = state.dualRightChromeHeight()
        let keysNaturalHeight = state.railKeysHeight(count: items.count)
        let needsScroll = chromeHeight + keysNaturalHeight > effectiveMaxHeight
        let scrollLimit = max(120, effectiveMaxHeight - chromeHeight)

        return VStack(spacing: 5) {
            railHeader(title: "右·功能", showStatusDot: false)

            railControlsRow(isLarge: isLarge)

            dualRightTabBar(isLarge: isLarge)

            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    railKeyColumn(items: items, preset: preset)
                }
                .frame(height: scrollLimit)
            } else {
                railKeyColumn(items: items, preset: preset)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .frame(width: preset.railWidth, alignment: .top)
        .modifier(GlassPanelModifier(cornerRadius: DesignTokens.Radius.large, opacity: state.panelOpacity))
    }

    // MARK: - Rail Shared Helpers
    private func railHeader(title: String, showStatusDot: Bool) -> some View {
        let isLarge = state.sizePreset == .large
        return VStack(spacing: 3) {
            Capsule()
                .fill(DesignTokens.textMuted.opacity(0.45))
                .frame(width: isLarge ? 28 : 22, height: 3.5)

            HStack(spacing: 4) {
                if showStatusDot {
                    Circle()
                        .fill(state.isAccessibilityGranted ? DesignTokens.success : DesignTokens.warning)
                        .frame(width: 6, height: 6)
                }

                if let feedback = state.feedbackText {
                    Text(feedback)
                        .font(.system(size: isLarge ? 10 : 9, weight: .medium, design: .monospaced))
                        .foregroundColor(DesignTokens.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                                .fill(DesignTokens.accentSoft)
                        )
                        .transition(.opacity)
                } else {
                    Text(title)
                        .font(.system(size: isLarge ? 11 : 10, weight: .semibold))
                        .foregroundColor(DesignTokens.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .frame(height: 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: isLarge ? 30 : 26)
        .contentShape(Rectangle())
        .overlay {
            WindowDragOverlay()
        }
        .help("拖动移动面板，靠近屏幕边缘自动吸附")
    }

    private func railControlsRow(isLarge: Bool) -> some View {
        let height: CGFloat = isLarge ? 26 : 22
        let pct = Int(round(state.panelOpacity * 100))
        return HStack(spacing: 3) {
            RailMicroButton(
                title: isLarge ? "标" : "大",
                symbol: nil,
                height: height,
                isLarge: isLarge
            ) {
                state.sizePreset = isLarge ? .standard : .large
            }
            .help(isLarge ? "切换标准尺寸" : "切换大按钮模式")

            RailMicroButton(
                title: nil,
                symbol: "circle.lefthalf.filled",
                height: height,
                isLarge: isLarge
            ) {
                state.cycleOpacityPreset()
            }
            .help("切换透明度（当前 \(pct)%）")

            RailMicroButton(
                title: nil,
                symbol: "arrow.down.right.and.arrow.up.left",
                height: height,
                isLarge: isLarge
            ) {
                state.isCollapsed = true
            }
            .help("收起为胶囊")
        }
    }

    private func railSectionTabs(isLarge: Bool) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 2)
        let tabHeight: CGFloat = isLarge ? 26 : 22
        let op = state.panelOpacity
        return LazyVGrid(columns: columns, spacing: 3) {
            ForEach(RailSection.allCases) { section in
                let selected = state.activeRailSection == section
                Text(section.rawValue)
                    .font(.system(size: isLarge ? 11.5 : 10, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: tabHeight)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .fill(selected ? DesignTokens.glassKeySurface(opacity: op) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .strokeBorder(selected ? DesignTokens.accentBorder : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.activeRailSection = section
                    }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(DesignTokens.glassGroupSurface(opacity: op))
        )
    }

    private func dualRightTabBar(isLarge: Bool) -> some View {
        let tabHeight: CGFloat = isLarge ? 26 : 22
        let op = state.panelOpacity
        return HStack(spacing: 2) {
            ForEach(ShortcutTab.allCases) { tab in
                let selected = state.activeTab == tab
                Text(isLarge ? tab.compactTitle : tab.shortTitle)
                    .font(.system(size: isLarge ? 10.5 : 10, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .frame(height: tabHeight)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .fill(selected ? DesignTokens.glassKeySurface(opacity: op) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .strokeBorder(selected ? DesignTokens.accentBorder : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.activeTab = tab
                    }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(DesignTokens.glassGroupSurface(opacity: op))
        )
    }

    private func railKeyColumn(items: [ShortcutItem], preset: DesignTokens.SizePreset) -> some View {
        VStack(spacing: preset.railSpacing) {
            ForEach(items) { item in
                KeyButtonView(item: item, preset: preset, isRail: true) {
                    state.trigger(item, modifierManager: modifierManager)
                }
            }
        }
    }

    // MARK: - Panel Header
    private var headerBar: some View {
        let isLarge = state.sizePreset == .large
        let pct = Int(round(state.panelOpacity * 100))
        return HStack(spacing: 5) {
            HStack(spacing: 5) {
                DragGripDots()

                Circle()
                    .fill(state.isAccessibilityGranted ? DesignTokens.success : DesignTokens.warning)
                    .frame(width: 7, height: 7)

                if let feedback = state.feedbackText {
                    Text(feedback)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(DesignTokens.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                                .fill(DesignTokens.accentSoft)
                        )
                        .lineLimit(1)
                        .transition(.opacity)
                } else {
                    Text("远控快捷键")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(DesignTokens.textPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .overlay {
                WindowDragOverlay()
            }
            .help("拖动移动面板，靠近屏幕边缘自动吸附")

            LayoutModeSwitcher(current: state.layoutMode, compact: false, isLarge: isLarge) { mode in
                state.switchLayoutMode(mode)
            }

            HeaderIconButton(
                title: isLarge ? "\(pct)%" : nil,
                symbol: "circle.lefthalf.filled",
                isActive: state.showOpacityBar
            ) {
                state.showOpacityBar.toggle()
            }
            .help("展开/收起面板透明度调节（当前 \(pct)%）")

            HeaderIconButton(
                title: isLarge ? "标准" : nil,
                symbol: isLarge ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
            ) {
                state.sizePreset = state.sizePreset == .standard ? .large : .standard
            }
            .help(isLarge ? "切换标准尺寸" : "切换大按钮模式")

            HeaderIconButton(
                title: isLarge ? "收起" : nil,
                symbol: "chevron.up"
            ) {
                state.isCollapsed = true
            }
            .help("收起为胶囊")
        }
        .frame(height: 28)
    }

    // MARK: - Accessibility Banner
    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundColor(DesignTokens.warning)

            Text("需要开启「辅助功能」权限")
                .font(.system(size: state.sizePreset == .large ? 12.5 : 11.5, weight: .medium))
                .foregroundColor(DesignTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.9)

            Spacer(minLength: 4)

            Text("去开启")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                        .fill(DesignTokens.accent)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    KeySynthesizer.requestAccessibilityPrompt()
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(DesignTokens.warningSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .strokeBorder(DesignTokens.warning.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Sticky Modifiers (Panel)
    private func modifierSection(preset: DesignTokens.SizePreset) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ForEach(StickyModifier.allCases) { mod in
                    ModifierButtonView(
                        modifier: mod,
                        state: modifierManager.state(for: mod),
                        height: preset.modifierHeight,
                        isLarge: preset == .large
                    ) {
                        modifierManager.toggle(mod)
                        let newState = modifierManager.state(for: mod)
                        switch newState {
                        case .armed: state.showFeedback("\(mod.symbol) 单次")
                        case .locked: state.showFeedback("\(mod.symbol) 已锁")
                        case .off: state.showFeedback("\(mod.symbol) 已松")
                        }
                    }
                }
            }

            if modifierManager.hasAnyActive {
                HStack(spacing: 6) {
                    Text(modifierManager.activeHintText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(DesignTokens.textSecondary)
                        .lineLimit(1)

                    Spacer()

                    Text("清除")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(DesignTokens.danger)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                                .fill(DesignTokens.danger.opacity(0.12))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            modifierManager.releaseAll()
                            state.showFeedback("已清除修饰键")
                        }
                }
                .frame(height: 20)
                .padding(.horizontal, 2)
            }
        }
    }

    // MARK: - Tabs (Panel)
    private func tabBar(preset: DesignTokens.SizePreset) -> some View {
        let op = state.panelOpacity
        return HStack(spacing: 4) {
            ForEach(ShortcutTab.allCases) { tab in
                let selected = state.activeTab == tab
                Text(tab.rawValue)
                    .font(preset.tabFont)
                    .foregroundColor(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: preset == .large ? 26 : 22)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .fill(selected ? DesignTokens.glassKeySurface(opacity: op) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .strokeBorder(selected ? DesignTokens.accentBorder : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.activeTab = tab
                    }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(DesignTokens.glassGroupSurface(opacity: op))
        )
    }

    // MARK: - 4-column Key Grid (Panel)
    private func gridSection(items: [ShortcutItem], preset: DesignTokens.SizePreset) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(items) { item in
                KeyButtonView(item: item, preset: preset) {
                    state.trigger(item, modifierManager: modifierManager)
                }
            }
        }
    }
}

// MARK: - Reusable Controls

private struct GlassOpacityControl: View {
    @Binding var opacity: Double

    private let minVal = DesignTokens.OpacityPreset.minValue
    private let maxVal = DesignTokens.OpacityPreset.maxValue

    private var normalized: Double {
        let clamped = DesignTokens.clampedOpacity(opacity)
        return (clamped - minVal) / (maxVal - minVal)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(DesignTokens.textSecondary)

            GeometryReader { geo in
                let trackW = max(1, geo.size.width)
                let fillW = max(12, trackW * CGFloat(normalized))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(DesignTokens.glassBorderSubtle(opacity: opacity))
                        .frame(height: 10)

                    Capsule()
                        .fill(DesignTokens.accent.opacity(0.85))
                        .frame(width: fillW, height: 10)

                    // Subtle tick marks for 55%, 70%, 85%
                    ForEach([0.55, 0.70, 0.85], id: \.self) { mark in
                        let markPos = CGFloat((mark - minVal) / (maxVal - minVal)) * trackW
                        Circle()
                            .fill(Color.white.opacity(mark <= opacity ? 0.65 : 0.35))
                            .frame(width: 3, height: 3)
                            .offset(x: markPos - 1.5)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = min(1.0, max(0.0, Double(value.location.x / trackW)))
                            let next = minVal + ratio * (maxVal - minVal)
                            opacity = (next * 100).rounded() / 100
                        }
                )
            }
            .frame(height: 22)

            Text("\(Int(round(opacity * 100)))%")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundColor(DesignTokens.textPrimary)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(DesignTokens.glassGroupSurface(opacity: opacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .strokeBorder(DesignTokens.glassBorderSubtle(opacity: opacity), lineWidth: 1)
        )
    }
}

private struct LayoutModeSwitcher: View {
    let current: DesignTokens.LayoutMode
    let compact: Bool
    let isLarge: Bool
    let onSelect: (DesignTokens.LayoutMode) -> Void

    @Environment(\.glassOpacity) private var glassOpacity

    var body: some View {
        let innerHeight: CGFloat = compact ? (isLarge ? 20 : 16) : 18
        let buttonWidth: CGFloat? = compact ? nil : 22
        let iconSize: CGFloat = compact ? (isLarge ? 11 : 9.5) : 10.5

        HStack(spacing: 2) {
            ForEach(DesignTokens.LayoutMode.allCases) { mode in
                let selected = current == mode
                Image(systemName: mode.symbol)
                    .font(.system(size: iconSize, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? DesignTokens.accent : DesignTokens.textMuted)
                    .frame(width: buttonWidth)
                    .frame(maxWidth: compact ? .infinity : nil)
                    .frame(height: innerHeight)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .fill(selected ? DesignTokens.glassKeySurface(opacity: glassOpacity) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .strokeBorder(selected ? DesignTokens.accentBorder : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .help(mode.menuTitle)
                    .onTapGesture {
                        onSelect(mode)
                    }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .fill(DesignTokens.glassGroupSurface(opacity: glassOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .strokeBorder(DesignTokens.glassBorderSubtle(opacity: glassOpacity), lineWidth: 1)
        )
    }
}

private struct RailMicroButton: View {
    let title: String?
    let symbol: String?
    let height: CGFloat
    let isLarge: Bool
    let action: () -> Void

    @Environment(\.glassOpacity) private var glassOpacity
    @State private var isHovered = false

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: isLarge ? 11 : 9.5, weight: .semibold))
            } else if let title {
                Text(title)
                    .font(.system(size: isLarge ? 11.5 : 10, weight: .medium))
            }
        }
        .foregroundColor(DesignTokens.textSecondary)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .fill(isHovered ? DesignTokens.glassKeyHover(opacity: glassOpacity) : DesignTokens.glassGroupSurface(opacity: glassOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .strokeBorder(DesignTokens.glassBorderSubtle(opacity: glassOpacity), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { action() }
    }
}

private struct CompactAccessibilityButton: View {
    let isLarge: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: isLarge ? 10.5 : 9))
            Text("开权限")
                .font(.system(size: isLarge ? 11 : 9.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(DesignTokens.warning)
        .frame(maxWidth: .infinity)
        .frame(height: isLarge ? 28 : 24)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .fill(DesignTokens.warningSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .strokeBorder(DesignTokens.warning.opacity(0.45), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .help("开启辅助功能权限")
        .onTapGesture { action() }
    }
}

private struct CompactModifierGrid: View {
    @ObservedObject var modifierManager: ModifierManager
    let isLarge: Bool
    let onFeedback: (String) -> Void

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 2)
        let modHeight: CGFloat = isLarge ? 34 : 26

        VStack(spacing: 4) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(StickyModifier.allCases) { mod in
                    CompactModifierCell(
                        modifier: mod,
                        state: modifierManager.state(for: mod),
                        height: modHeight,
                        isLarge: isLarge
                    ) {
                        modifierManager.toggle(mod)
                        let newState = modifierManager.state(for: mod)
                        switch newState {
                        case .armed: onFeedback("\(mod.symbol) 单次")
                        case .locked: onFeedback("\(mod.symbol) 已锁")
                        case .off: onFeedback("\(mod.symbol) 已松")
                        }
                    }
                }
            }

            if modifierManager.hasAnyActive {
                Text("清除")
                    .font(.system(size: isLarge ? 10.5 : 9.5, weight: .semibold))
                    .foregroundColor(DesignTokens.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: isLarge ? 20 : 18)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .fill(DesignTokens.danger.opacity(0.12))
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        modifierManager.releaseAll()
                        onFeedback("已清除")
                    }
            }
        }
    }
}

private struct CompactModifierCell: View {
    let modifier: StickyModifier
    let state: ModifierState
    let height: CGFloat
    let isLarge: Bool
    let action: () -> Void

    @Environment(\.glassOpacity) private var glassOpacity
    @State private var isHovered = false

    var body: some View {
        let bg: Color = {
            switch state {
            case .off: return isHovered ? DesignTokens.glassKeyHover(opacity: glassOpacity) : DesignTokens.glassGroupSurface(opacity: glassOpacity)
            case .armed: return DesignTokens.accentSoft
            case .locked: return DesignTokens.warning
            }
        }()

        let fg: Color = {
            switch state {
            case .off: return DesignTokens.textSecondary
            case .armed: return DesignTokens.accent
            case .locked: return DesignTokens.warningForeground
            }
        }()

        let border: Color = {
            switch state {
            case .off: return DesignTokens.glassBorderSubtle(opacity: glassOpacity)
            case .armed: return DesignTokens.accentBorder
            case .locked: return DesignTokens.warning
            }
        }()

        HStack(spacing: 2) {
            Text(modifier.symbol)
                .font(.system(size: isLarge ? 13 : 11.5, weight: .semibold))
            if state == .locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: isLarge ? 8 : 7, weight: .bold))
            } else if state == .armed {
                Circle()
                    .fill(DesignTokens.accent)
                    .frame(width: 4, height: 4)
            }
        }
        .foregroundColor(fg)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .fill(bg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .strokeBorder(border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { action() }
    }
}

private struct HeaderIconButton: View {
    let title: String?
    let symbol: String
    var isActive: Bool = false
    let action: () -> Void

    @Environment(\.glassOpacity) private var glassOpacity
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
            if let title {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundColor(isActive ? DesignTokens.accent : DesignTokens.textSecondary)
        .padding(.horizontal, title == nil ? 6 : 7)
        .frame(minWidth: 24, minHeight: 22)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .fill(isActive ? DesignTokens.accentSoft : (isHovered ? DesignTokens.glassKeyHover(opacity: glassOpacity) : DesignTokens.glassGroupSurface(opacity: glassOpacity)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .strokeBorder(isActive ? DesignTokens.accentBorder : DesignTokens.glassBorderSubtle(opacity: glassOpacity), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { action() }
    }
}

private struct ModifierButtonView: View {
    let modifier: StickyModifier
    let state: ModifierState
    let height: CGFloat
    let isLarge: Bool
    let action: () -> Void

    @Environment(\.glassOpacity) private var glassOpacity
    @State private var isHovered = false

    var body: some View {
        let bg: Color = {
            switch state {
            case .off: return isHovered ? DesignTokens.glassKeyHover(opacity: glassOpacity) : DesignTokens.glassGroupSurface(opacity: glassOpacity)
            case .armed: return DesignTokens.accentSoft
            case .locked: return DesignTokens.warning
            }
        }()

        let fg: Color = {
            switch state {
            case .off: return DesignTokens.textSecondary
            case .armed: return DesignTokens.accent
            case .locked: return DesignTokens.warningForeground
            }
        }()

        let border: Color = {
            switch state {
            case .off: return DesignTokens.glassBorderSubtle(opacity: glassOpacity)
            case .armed: return DesignTokens.accentBorder
            case .locked: return DesignTokens.warning
            }
        }()

        HStack(spacing: 4) {
            Text(modifier.symbol)
                .font(.system(size: isLarge ? 14 : 12.5, weight: .semibold))
            Text(modifier.shortName)
                .font(.system(size: isLarge ? 12.5 : 11, weight: .medium))
            if state == .locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8.5, weight: .bold))
            } else if state == .armed {
                Circle()
                    .fill(DesignTokens.accent)
                    .frame(width: 5, height: 5)
            }
        }
        .foregroundColor(fg)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(bg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .strokeBorder(border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { action() }
    }
}

private struct KeyButtonView: View {
    let item: ShortcutItem
    let preset: DesignTokens.SizePreset
    var isRail: Bool = false
    let action: () -> Void

    @Environment(\.glassOpacity) private var glassOpacity
    @State private var isPressed = false
    @State private var isHovered = false
    @State private var repeatStartTimer: Timer?
    @State private var repeatTimer: Timer?

    var body: some View {
        let labelFont = isRail ? preset.railLabelFont : preset.labelFont
        let hintFont = isRail ? preset.railHintFont : preset.hintFont
        let iconSize: CGFloat = isRail ? preset.railIconSize : (preset == .large ? 12 : 10.5)
        let buttonHeight = isRail ? preset.railKeyHeight : preset.keyHeight
        let hPadding: CGFloat = isRail ? 2 : 3
        let minScale: CGFloat = isRail ? 0.72 : 0.85

        VStack(spacing: isRail ? 0.5 : 1) {
            if let symbol = item.symbol {
                HStack(spacing: isRail ? 2 : 3) {
                    Image(systemName: symbol)
                        .font(.system(size: iconSize, weight: .semibold))
                    Text(item.title)
                        .font(labelFont)
                        .lineLimit(1)
                        .minimumScaleFactor(minScale)
                }
                .foregroundColor(DesignTokens.textPrimary)
            } else {
                Text(item.title)
                    .font(labelFont)
                    .foregroundColor(DesignTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(minScale)
            }

            if !item.hint.isEmpty {
                Text(item.hint)
                    .font(hintFont)
                    .foregroundColor(DesignTokens.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(isRail ? 0.72 : 0.8)
            }
        }
        .padding(.horizontal, hPadding)
        .frame(maxWidth: .infinity)
        .frame(height: buttonHeight)
        .background(
            RoundedRectangle(cornerRadius: isRail ? DesignTokens.Radius.small : DesignTokens.Radius.medium, style: .continuous)
                .fill(isPressed ? DesignTokens.glassKeyPressed(opacity: glassOpacity) : (isHovered ? DesignTokens.glassKeyHover(opacity: glassOpacity) : DesignTokens.glassKeySurface(opacity: glassOpacity)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: isRail ? DesignTokens.Radius.small : DesignTokens.Radius.medium, style: .continuous)
                .strokeBorder(isPressed ? DesignTokens.accentBorder : DesignTokens.glassBorderSubtle(opacity: glassOpacity), lineWidth: 1)
        )
        .scaleEffect(isPressed ? 0.97 : 1.0)
        .animation(.easeOut(duration: 0.08), value: isPressed)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed {
                        isPressed = true
                        action()
                        if item.repeatable {
                            startAutoRepeat()
                        }
                    }
                }
                .onEnded { _ in
                    isPressed = false
                    stopAutoRepeat()
                }
        )
        .onDisappear {
            stopAutoRepeat()
        }
    }

    private func startAutoRepeat() {
        stopAutoRepeat()
        repeatStartTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { _ in
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.075, repeats: true) { _ in
                Task { @MainActor in
                    action()
                }
            }
        }
    }

    private func stopAutoRepeat() {
        repeatStartTimer?.invalidate()
        repeatStartTimer = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}

private struct DragGripDots: View {
    var body: some View {
        VStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2.5) {
                    Circle()
                        .fill(DesignTokens.textMuted.opacity(0.55))
                        .frame(width: 2, height: 2)
                    Circle()
                        .fill(DesignTokens.textMuted.opacity(0.55))
                        .frame(width: 2, height: 2)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
