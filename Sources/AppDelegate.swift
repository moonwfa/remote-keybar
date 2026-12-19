import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = KeyBarState()
    private let modifierManager = ModifierManager()

    private var panel: NonActivatingPanel!
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var toggleCollapseItem: NSMenuItem!
    private var largeSizeItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var permissionTimer: Timer?
    private var sleepObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        state.onLayoutChange = { [weak self] in
            self?.syncPanelSize()
        }
        state.panelFrameProvider = { [weak self] in
            self?.panel?.frame
        }
        state.onHidePanel = { [weak self] in
            self?.panel?.orderOut(nil)
        }
        state.onShowPanel = { [weak self] in
            self?.panel?.orderFrontRegardless()
        }

        let rootView = KeyBarView(state: state, modifierManager: modifierManager)
        panel = NonActivatingPanel(rootView: rootView)

        let initialSize = currentPanelSize()
        panel.restoreInitialPosition(for: initialSize)
        panel.orderFrontRegardless()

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
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        modifierManager.releaseAll()
    }

    private func currentPanelSize() -> NSSize {
        if state.isCollapsed {
            return state.preferredPanelSize(hasActiveModifierBanner: modifierManager.hasAnyActive)
        }
        if let hosting = panel?.contentView {
            hosting.layoutSubtreeIfNeeded()
            let fit = hosting.fittingSize
            if fit.width > 100 && fit.height > 100 {
                return NSSize(width: state.sizePreset.panelWidth, height: ceil(fit.height))
            }
        }
        return state.preferredPanelSize(hasActiveModifierBanner: modifierManager.hasAnyActive)
    }

    private func syncPanelSize() {
        let newSize = currentPanelSize()
        panel.resizeKeepingTopRight(to: newSize)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let refined = self.currentPanelSize()
            if abs(refined.height - self.panel.frame.height) > 1 || abs(refined.width - self.panel.frame.width) > 1 {
                self.panel.resizeKeepingTopRight(to: refined)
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

        menu.addItem(.separator())

        let releaseItem = NSMenuItem(title: "释放所有修饰键", action: #selector(releaseAllModifiers), keyEquivalent: "")
        releaseItem.target = self
        menu.addItem(releaseItem)

        let resetPosItem = NSMenuItem(title: "重置面板位置（右下角）", action: #selector(resetPanelPosition), keyEquivalent: "")
        resetPosItem.target = self
        menu.addItem(resetPosItem)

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
                    self.syncPanelSize()
                    self.schedulePermissionTimer(interval: granted ? 5.0 : 1.5)
                }
            }
        }
    }

    @objc private func togglePanelVisibility() {
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            let size = state.preferredPanelSize(hasActiveModifierBanner: modifierManager.hasAnyActive)
            panel.resizeKeepingTopRight(to: size)
            panel.orderFrontRegardless()
        }
    }

    @objc private func toggleCollapsed() {
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        state.isCollapsed.toggle()
    }

    @objc private func toggleLargeSize() {
        state.sizePreset = state.sizePreset == .large ? .standard : .large
    }

    @objc private func releaseAllModifiers() {
        modifierManager.releaseAll()
        state.showFeedback("已清除修饰键")
    }

    @objc private func resetPanelPosition() {
        let size = state.preferredPanelSize(hasActiveModifierBanner: modifierManager.hasAnyActive)
        panel.resetToBottomRight(for: size)
        panel.orderFrontRegardless()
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
