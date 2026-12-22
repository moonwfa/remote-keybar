import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = KeyBarState()
    private let modifierManager = ModifierManager()

    private var primaryPanel: NonActivatingPanel!
    private var secondaryPanel: NonActivatingPanel!
    private var isUserHidden = false

    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var toggleCollapseItem: NSMenuItem!
    private var largeSizeItem: NSMenuItem!
    private var opacitySubmenuItem: NSMenuItem!
    private var opacityItems: [Double: NSMenuItem] = [:]
    private var modeItems: [DesignTokens.LayoutMode: NSMenuItem] = [:]
    private var dockLeftItem: NSMenuItem!
    private var dockRightItem: NSMenuItem!
    private var autoEdgeSnapItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var permissionTimer: Timer?
    private var sleepObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        state.onLayoutChange = { [weak self] in
            self?.syncPanels(modeChanged: false)
        }
        state.onLayoutModeChange = { [weak self] in
            self?.syncPanels(modeChanged: true)
        }
        state.onOpacityChange = { [weak self] opacity in
            self?.applyOpacityToPanels(opacity)
            self?.refreshMenuState()
        }
        state.onAutoEdgeSnapChange = { [weak self] enabled in
            self?.primaryPanel?.autoEdgeSnapEnabled = enabled
            self?.secondaryPanel?.autoEdgeSnapEnabled = enabled
            self?.refreshMenuState()
        }
        state.panelFramesProvider = { [weak self] in
            guard let self else { return [] }
            var frames: [NSRect] = []
            if self.primaryPanel?.isVisible == true {
                frames.append(self.primaryPanel.frame)
            }
            if self.secondaryPanel?.isVisible == true {
                frames.append(self.secondaryPanel.frame)
            }
            return frames
        }
        state.maxPanelHeightProvider = { [weak self] in
            self?.primaryPanel?.maxAvailableHeight() ?? 900
        }
        state.onHidePanel = { [weak self] in
            self?.primaryPanel?.orderOut(nil)
            self?.secondaryPanel?.orderOut(nil)
        }
        state.onShowPanel = { [weak self] in
            self?.showActivePanelsIfNotHidden()
        }

        let primaryView = KeyBarView(state: state, modifierManager: modifierManager, role: .primary)
        primaryPanel = NonActivatingPanel(rootView: primaryView)
        primaryPanel.autoEdgeSnapEnabled = state.autoEdgeSnap
        primaryPanel.onSnapFeedback = { [weak self] text in
            self?.state.showFeedback(text)
        }

        let secondaryView = KeyBarView(state: state, modifierManager: modifierManager, role: .dualLeft)
        secondaryPanel = NonActivatingPanel(rootView: secondaryView)
        secondaryPanel.autoEdgeSnapEnabled = state.autoEdgeSnap
        secondaryPanel.onSnapFeedback = { [weak self] text in
            self?.state.showFeedback(text)
        }

        syncPanels(modeChanged: true)
        applyOpacityToPanels(state.panelOpacity)

        setupStatusItem()
        startPermissionPolling()

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.modifierManager.releaseAll()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.primaryPanel?.ensureOnScreen()
                self?.secondaryPanel?.ensureOnScreen()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        modifierManager.releaseAll()
    }

    private func showActivePanelsIfNotHidden() {
        guard !isUserHidden else { return }
        primaryPanel?.orderFrontRegardless()
        if !state.isCollapsed && state.layoutMode == .dualRail {
            secondaryPanel?.orderFrontRegardless()
        } else {
            secondaryPanel?.orderOut(nil)
        }
    }

    private func storageConfigForPrimary() -> (key: String?, anchor: PanelAnchor, defaultPlacement: DefaultPlacement) {
        switch state.layoutMode {
        case .panel:
            return (NonActivatingPanel.panelStorageKey, .topRight, .bottomRight)
        case .singleRail:
            return (NonActivatingPanel.singleRailStorageKey, .topRight, .rightEdgeCentered)
        case .dualRail:
            return (NonActivatingPanel.dualRightStorageKey, .topRight, .rightEdgeCentered)
        }
    }

    private func currentPrimarySize() -> NSSize {
        let maxHeight = primaryPanel?.maxAvailableHeight() ?? 900
        if state.isCollapsed {
            return state.preferredPrimarySize(hasActiveModifierBanner: modifierManager.hasAnyActive, maxHeight: maxHeight)
        }
        if let hosting = primaryPanel?.contentView {
            hosting.layoutSubtreeIfNeeded()
            let fit = hosting.fittingSize
            let expectedWidth = state.layoutMode == .panel ? state.sizePreset.panelWidth : state.sizePreset.railWidth
            if fit.width > 40 && fit.height > 80 {
                return NSSize(width: expectedWidth, height: ceil(min(fit.height, maxHeight)))
            }
        }
        return state.preferredPrimarySize(hasActiveModifierBanner: modifierManager.hasAnyActive, maxHeight: maxHeight)
    }

    private func currentSecondarySize() -> NSSize {
        let maxHeight = secondaryPanel?.maxAvailableHeight() ?? 900
        if let hosting = secondaryPanel?.contentView {
            hosting.layoutSubtreeIfNeeded()
            let fit = hosting.fittingSize
            if fit.width > 40 && fit.height > 80 {
                return NSSize(width: state.sizePreset.railWidth, height: ceil(min(fit.height, maxHeight)))
            }
        }
        return state.preferredDualLeftSize(hasActiveModifierBanner: modifierManager.hasAnyActive, maxHeight: maxHeight)
    }

    private func syncPanels(modeChanged: Bool) {
        let config = storageConfigForPrimary()
        if modeChanged {
            primaryPanel.configureStorage(key: config.key, anchor: config.anchor)
        }

        let primarySize = state.preferredPrimarySize(
            hasActiveModifierBanner: modifierManager.hasAnyActive,
            maxHeight: primaryPanel.maxAvailableHeight()
        )
        if modeChanged {
            primaryPanel.restorePosition(for: primarySize, defaultPlacement: config.defaultPlacement)
        } else {
            primaryPanel.resizeKeepingAnchor(to: primarySize)
        }

        if !state.isCollapsed && state.layoutMode == .dualRail {
            let shouldRestoreSecondary = modeChanged || !secondaryPanel.isVisible
            if shouldRestoreSecondary {
                secondaryPanel.configureStorage(key: NonActivatingPanel.dualLeftStorageKey, anchor: .topLeft)
            }
            let secondarySize = state.preferredDualLeftSize(
                hasActiveModifierBanner: modifierManager.hasAnyActive,
                maxHeight: secondaryPanel.maxAvailableHeight()
            )
            if shouldRestoreSecondary {
                secondaryPanel.restorePosition(for: secondarySize, defaultPlacement: .leftEdgeCentered)
            } else {
                secondaryPanel.resizeKeepingAnchor(to: secondarySize)
            }
        } else {
            secondaryPanel.orderOut(nil)
        }

        showActivePanelsIfNotHidden()

        // Refine height on next runloop pass after SwiftUI lays out the new content
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let refinedPrimary = self.currentPrimarySize()
            if abs(refinedPrimary.height - self.primaryPanel.frame.height) > 1
                || abs(refinedPrimary.width - self.primaryPanel.frame.width) > 1 {
                self.primaryPanel.resizeKeepingAnchor(to: refinedPrimary)
            }
            if !self.state.isCollapsed && self.state.layoutMode == .dualRail {
                let refinedSecondary = self.currentSecondarySize()
                if abs(refinedSecondary.height - self.secondaryPanel.frame.height) > 1
                    || abs(refinedSecondary.width - self.secondaryPanel.frame.width) > 1 {
                    self.secondaryPanel.resizeKeepingAnchor(to: refinedSecondary)
                }
            }
        }

        refreshMenuState()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "远控快捷键")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "远控快捷键"
        }

        menu = NSMenu()
        menu.delegate = self

        let toggleShowItem = NSMenuItem(title: "显示 / 隐藏面板", action: #selector(togglePanelVisibility), keyEquivalent: "")
        toggleShowItem.target = self
        menu.addItem(toggleShowItem)

        toggleCollapseItem = NSMenuItem(title: "展开 / 收起为胶囊", action: #selector(toggleCollapsed), keyEquivalent: "")
        toggleCollapseItem.target = self
        menu.addItem(toggleCollapseItem)

        largeSizeItem = NSMenuItem(title: "大按钮模式（iPhone 友好）", action: #selector(toggleLargeSize), keyEquivalent: "")
        largeSizeItem.target = self
        menu.addItem(largeSizeItem)

        opacitySubmenuItem = NSMenuItem(title: "面板透明度（70%）", action: nil, keyEquivalent: "")
        let opacityMenu = NSMenu()
        for preset in DesignTokens.OpacityPreset.allPresets {
            let item = NSMenuItem(
                title: DesignTokens.OpacityPreset.menuTitle(for: preset),
                action: #selector(selectOpacityPreset(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset
            opacityItems[preset] = item
            opacityMenu.addItem(item)
        }
        opacitySubmenuItem.submenu = opacityMenu
        menu.addItem(opacitySubmenuItem)

        menu.addItem(.separator())

        for mode in DesignTokens.LayoutMode.allCases {
            let item = NSMenuItem(title: mode.menuTitle, action: #selector(selectLayoutMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            modeItems[mode] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())

        dockLeftItem = NSMenuItem(title: "单竖条靠左贴边", action: #selector(dockSingleRailLeft), keyEquivalent: "")
        dockLeftItem.target = self
        menu.addItem(dockLeftItem)

        dockRightItem = NSMenuItem(title: "单竖条靠右贴边", action: #selector(dockSingleRailRight), keyEquivalent: "")
        dockRightItem.target = self
        menu.addItem(dockRightItem)

        autoEdgeSnapItem = NSMenuItem(title: "自动边缘吸附", action: #selector(toggleAutoEdgeSnap), keyEquivalent: "")
        autoEdgeSnapItem.target = self
        menu.addItem(autoEdgeSnapItem)

        let resetPosItem = NSMenuItem(title: "重置当前形态位置", action: #selector(resetPanelPosition), keyEquivalent: "")
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        let releaseItem = NSMenuItem(title: "释放所有修饰键", action: #selector(releaseAllModifiers), keyEquivalent: "")
        releaseItem.target = self
        menu.addItem(releaseItem)

        permissionItem = NSMenuItem(title: "辅助功能权限：检查中", action: #selector(handlePermissionMenuClick), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出远控快捷键", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        refreshMenuState()
    }

    private func refreshMenuState() {
        toggleCollapseItem?.title = state.isCollapsed ? "展开面板" : "收起为胶囊"
        largeSizeItem?.state = state.sizePreset == .large ? .on : .off

        let pct = Int(round(state.panelOpacity * 100))
        opacitySubmenuItem?.title = "面板透明度（\(pct)%）"
        let nearest = DesignTokens.OpacityPreset.allPresets.min { abs($0 - state.panelOpacity) < abs($1 - state.panelOpacity) }
        for (preset, item) in opacityItems {
            item.state = (nearest == preset) ? .on : .off
        }

        for (mode, item) in modeItems {
            item.state = state.layoutMode == mode ? .on : .off
        }

        let isSingleRail = state.layoutMode == .singleRail && !state.isCollapsed
        dockLeftItem?.isEnabled = isSingleRail
        dockRightItem?.isEnabled = isSingleRail
        autoEdgeSnapItem?.state = state.autoEdgeSnap ? .on : .off

        if state.isAccessibilityGranted {
            permissionItem?.title = "辅助功能权限：已授权"
        } else {
            permissionItem?.title = "辅助功能权限：未授权（去设置）"
        }
    }

    private func startPermissionPolling() {
        let initial = KeySynthesizer.isAccessibilityGranted()
        state.isAccessibilityGranted = initial
        schedulePermissionTimer(interval: initial ? 5.0 : 1.5)
    }

    private func schedulePermissionTimer(interval: TimeInterval) {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let granted = KeySynthesizer.isAccessibilityGranted()
                if granted != self.state.isAccessibilityGranted {
                    self.state.isAccessibilityGranted = granted
                    self.refreshMenuState()
                    self.syncPanels(modeChanged: false)
                    self.schedulePermissionTimer(interval: granted ? 5.0 : 1.5)
                }
            }
        }
    }

    @objc private func togglePanelVisibility() {
        if isUserHidden || !primaryPanel.isVisible {
            isUserHidden = false
            syncPanels(modeChanged: false)
        } else {
            isUserHidden = true
            primaryPanel.orderOut(nil)
            secondaryPanel.orderOut(nil)
        }
    }

    @objc private func toggleCollapsed() {
        isUserHidden = false
        state.isCollapsed.toggle()
    }

    @objc private func toggleLargeSize() {
        state.sizePreset = state.sizePreset == .large ? .standard : .large
    }

    @objc private func selectOpacityPreset(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Double else { return }
        state.setOpacity(value, showToast: true)
    }

    private func applyOpacityToPanels(_ opacity: Double) {
        primaryPanel?.applyPanelOpacity(opacity)
        secondaryPanel?.applyPanelOpacity(opacity)
    }

    @objc private func selectLayoutMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DesignTokens.LayoutMode(rawValue: raw) else { return }
        isUserHidden = false
        if state.isCollapsed {
            state.layoutMode = mode
            state.isCollapsed = false
        } else {
            state.layoutMode = mode
        }
        state.showFeedback("已切\(mode.displayName)")
    }

    @objc private func dockSingleRailLeft() {
        guard state.layoutMode == .singleRail else { return }
        isUserHidden = false
        state.isCollapsed = false
        let size = currentPrimarySize()
        primaryPanel.configureStorage(key: NonActivatingPanel.singleRailStorageKey, anchor: .topLeft)
        primaryPanel.resetPosition(for: size, placement: .leftEdgeCentered)
        showActivePanelsIfNotHidden()
        state.showFeedback("已靠左贴边")
    }

    @objc private func dockSingleRailRight() {
        guard state.layoutMode == .singleRail else { return }
        isUserHidden = false
        state.isCollapsed = false
        let size = currentPrimarySize()
        primaryPanel.configureStorage(key: NonActivatingPanel.singleRailStorageKey, anchor: .topRight)
        primaryPanel.resetPosition(for: size, placement: .rightEdgeCentered)
        showActivePanelsIfNotHidden()
        state.showFeedback("已靠右贴边")
    }

    @objc private func toggleAutoEdgeSnap() {
        state.autoEdgeSnap.toggle()
        state.showFeedback(state.autoEdgeSnap ? "已开边缘吸附" : "已关边缘吸附")
    }

    @objc private func releaseAllModifiers() {
        modifierManager.releaseAll()
        state.showFeedback("已清除修饰键")
    }

    @objc private func resetPanelPosition() {
        isUserHidden = false
        let primarySize = state.preferredPrimarySize(
            hasActiveModifierBanner: modifierManager.hasAnyActive,
            maxHeight: primaryPanel.maxAvailableHeight()
        )
        switch state.layoutMode {
        case .panel:
            primaryPanel.configureStorage(key: NonActivatingPanel.panelStorageKey, anchor: .topRight)
            primaryPanel.resetPosition(for: primarySize, placement: .bottomRight)
        case .singleRail:
            primaryPanel.configureStorage(key: NonActivatingPanel.singleRailStorageKey, anchor: .topRight)
            primaryPanel.resetPosition(for: primarySize, placement: .rightEdgeCentered)
        case .dualRail:
            primaryPanel.configureStorage(key: NonActivatingPanel.dualRightStorageKey, anchor: .topRight)
            primaryPanel.resetPosition(for: primarySize, placement: .rightEdgeCentered)
            let secondarySize = state.preferredDualLeftSize(
                hasActiveModifierBanner: modifierManager.hasAnyActive,
                maxHeight: secondaryPanel.maxAvailableHeight()
            )
            secondaryPanel.configureStorage(key: NonActivatingPanel.dualLeftStorageKey, anchor: .topLeft)
            secondaryPanel.resetPosition(for: secondarySize, placement: .leftEdgeCentered)
        }
        showActivePanelsIfNotHidden()
        state.showFeedback("已重置位置")
    }

    @objc private func handlePermissionMenuClick() {
        KeySynthesizer.requestAccessibilityPrompt()
    }

    @objc private func quitApp() {
        modifierManager.releaseAll()
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        state.isAccessibilityGranted = KeySynthesizer.isAccessibilityGranted()
        refreshMenuState()
    }
}
