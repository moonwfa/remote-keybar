import AppKit
import Combine
import SwiftUI

@MainActor
final class KeyBarState: ObservableObject {
    private static let collapsedKey = "ui.collapsed"
    private static let sizePresetKey = "ui.sizePreset"
    private static let activeTabKey = "ui.activeTab"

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

    @Published var activeTab: ShortcutTab {
        didSet {
            UserDefaults.standard.set(activeTab.rawValue, forKey: Self.activeTabKey)
        }
    }

    @Published var isAccessibilityGranted: Bool = KeySynthesizer.isAccessibilityGranted()
    @Published var feedbackText: String?

    var onLayoutChange: (() -> Void)?
    var panelFrameProvider: (() -> NSRect?)?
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
        if let rawTab = UserDefaults.standard.string(forKey: Self.activeTabKey),
           let tab = ShortcutTab(rawValue: rawTab) {
            self.activeTab = tab
        } else {
            self.activeTab = .ai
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
            KeySynthesizer.smartScroll(up: up, excludePanelFrame: panelFrameProvider?())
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

    func preferredPanelSize(hasActiveModifierBanner: Bool) -> NSSize {
        if isCollapsed {
            let width: CGFloat = hasActiveModifierBanner ? 168 : 126
            return NSSize(width: width, height: 38)
        }

        let width = sizePreset.panelWidth
        let padding: CGFloat = 12 * 2
        let headerHeight: CGFloat = 28
        let bannerHeight: CGFloat = isAccessibilityGranted ? 0 : (sizePreset == .large ? 44 : 40) + 8
        let modifierHeight = sizePreset.modifierHeight
        let modifierHintHeight: CGFloat = hasActiveModifierBanner ? 24 : 0
        let coreHeight = sizePreset.keyHeight * 2 + 6
        let pagingHeight = sizePreset.keyHeight
        let dividerAndLabels: CGFloat = 1 + 8 + 8
        let tabBarHeight: CGFloat = sizePreset == .large ? 32 : 28
        let tabGridHeight = sizePreset.keyHeight * 3 + 6 * 2
        let verticalGaps: CGFloat = 8 + 8 + 6 + 8 + 8 + 8 + (hasActiveModifierBanner ? 4 : 0)

        let totalHeight = padding
            + headerHeight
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
    }
}

struct KeyBarView: View {
    @ObservedObject var state: KeyBarState
    @ObservedObject var modifierManager: ModifierManager

    var body: some View {
        Group {
            if state.isCollapsed {
                collapsedCapsule
            } else {
                expandedPanel
            }
        }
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
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous)
                .fill(DesignTokens.panelSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous)
                .strokeBorder(DesignTokens.borderStrong, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous))
        .onTapGesture {
            state.isCollapsed = false
        }
    }

    // MARK: - Expanded Panel
    private var expandedPanel: some View {
        let preset = state.sizePreset

        return VStack(alignment: .leading, spacing: 8) {
            headerBar

            if !state.isAccessibilityGranted {
                accessibilityBanner
            }

            modifierSection(preset: preset)

            gridSection(items: ShortcutConfig.coreEdit, preset: preset)

            gridSection(items: ShortcutConfig.quickPaging, preset: preset)

            Rectangle()
                .fill(DesignTokens.borderSubtle)
                .frame(height: 1)
                .padding(.vertical, 2)

            tabBar(preset: preset)

            gridSection(items: ShortcutConfig.items(for: state.activeTab), preset: preset)
        }
        .padding(12)
        .frame(width: preset.panelWidth, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous)
                .fill(DesignTokens.panelSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous)
                .strokeBorder(DesignTokens.borderStrong, lineWidth: 1)
        )
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.isAccessibilityGranted ? DesignTokens.success : DesignTokens.warning)
                .frame(width: 7, height: 7)

            Text("远控快捷键")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(DesignTokens.textPrimary)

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
            }

            Spacer(minLength: 4)

            HeaderIconButton(
                title: state.sizePreset == .large ? "标准" : "大按钮",
                symbol: state.sizePreset == .large ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
            ) {
                state.sizePreset = state.sizePreset == .standard ? .large : .standard
            }

            HeaderIconButton(
                title: "收起",
                symbol: "chevron.up"
            ) {
                state.isCollapsed = true
            }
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

    // MARK: - Sticky Modifiers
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

    // MARK: - Tabs
    private func tabBar(preset: DesignTokens.SizePreset) -> some View {
        HStack(spacing: 4) {
            ForEach(ShortcutTab.allCases) { tab in
                let selected = state.activeTab == tab
                Text(tab.rawValue)
                    .font(preset.tabFont)
                    .foregroundColor(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: preset == .large ? 26 : 22)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                            .fill(selected ? DesignTokens.keySurface : Color.clear)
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
                .fill(DesignTokens.groupSurface)
        )
    }

    // MARK: - 4-column Key Grid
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

private struct HeaderIconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
        }
        .foregroundColor(DesignTokens.textSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .fill(isHovered ? DesignTokens.keyHover : DesignTokens.groupSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous)
                .strokeBorder(DesignTokens.borderSubtle, lineWidth: 1)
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

    @State private var isHovered = false

    var body: some View {
        let bg: Color = {
            switch state {
            case .off: return isHovered ? DesignTokens.keyHover : DesignTokens.groupSurface
            case .armed: return DesignTokens.accentSoft
            case .locked: return DesignTokens.warning
            }
        }()

        let fg: Color = {
            switch state {
            case .off: return DesignTokens.textSecondary
            case .armed: return DesignTokens.accent
            case .locked: return .white
            }
        }()

        let border: Color = {
            switch state {
            case .off: return DesignTokens.borderSubtle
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
    let action: () -> Void

    @State private var isPressed = false
    @State private var isHovered = false
    @State private var repeatStartTimer: Timer?
    @State private var repeatTimer: Timer?

    var body: some View {
        VStack(spacing: 1) {
            if let symbol = item.symbol {
                HStack(spacing: 3) {
                    Image(systemName: symbol)
                        .font(.system(size: preset == .large ? 12 : 10.5, weight: .semibold))
                    Text(item.title)
                        .font(preset.labelFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundColor(DesignTokens.textPrimary)
            } else {
                Text(item.title)
                    .font(preset.labelFont)
                    .foregroundColor(DesignTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            if !item.hint.isEmpty {
                Text(item.hint)
                    .font(preset.hintFont)
                    .foregroundColor(DesignTokens.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .frame(height: preset.keyHeight)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .fill(isPressed ? DesignTokens.keyPressed : (isHovered ? DesignTokens.keyHover : DesignTokens.keySurface))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.medium, style: .continuous)
                .strokeBorder(isPressed ? DesignTokens.accentBorder : DesignTokens.borderSubtle, lineWidth: 1)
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
