import AppKit
import Carbon
import Combine
import CoreGraphics
import Foundation

enum StickyModifier: String, CaseIterable, Identifiable {
    case command
    case control
    case option
    case shift

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .command: return "⌘"
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        }
    }

    var shortName: String {
        switch self {
        case .command: return "Cmd"
        case .control: return "Ctrl"
        case .option: return "Alt"
        case .shift: return "Shift"
        }
    }

    var keyCode: CGKeyCode {
        switch self {
        case .command: return CGKeyCode(kVK_Command)
        case .control: return CGKeyCode(kVK_Control)
        case .option: return CGKeyCode(kVK_Option)
        case .shift: return CGKeyCode(kVK_Shift)
        }
    }

    var flag: CGEventFlags {
        switch self {
        case .command: return .maskCommand
        case .control: return .maskControl
        case .option: return .maskAlternate
        case .shift: return .maskShift
        }
    }
}

enum ModifierState: Equatable {
    case off
    case armed
    case locked
}

@MainActor
final class ModifierManager: ObservableObject {
    @Published private(set) var states: [StickyModifier: ModifierState] = {
        var dict: [StickyModifier: ModifierState] = [:]
        for mod in StickyModifier.allCases { dict[mod] = .off }
        return dict
    }()

    private var lastArmedAt: [StickyModifier: Date] = [:]
    private var globalMonitor: Any?
    private var safetyTimer: Timer?
    private var pendingReleaseWork: DispatchWorkItem?

    private let modifierKeyCodes: Set<UInt16> = [
        UInt16(kVK_Command), UInt16(kVK_RightCommand),
        UInt16(kVK_Control), UInt16(kVK_RightControl),
        UInt16(kVK_Option), UInt16(kVK_RightOption),
        UInt16(kVK_Shift), UInt16(kVK_RightShift),
        UInt16(kVK_CapsLock), UInt16(kVK_Function)
    ]

    var activeFlags: CGEventFlags {
        var flags: CGEventFlags = []
        for mod in StickyModifier.allCases {
            if states[mod] != .off {
                flags.insert(mod.flag)
            }
        }
        return flags
    }

    var hasAnyActive: Bool {
        states.values.contains { $0 != .off }
    }

    var hasArmed: Bool {
        states.values.contains { $0 == .armed }
    }

    var activeSymbolsText: String {
        StickyModifier.allCases
            .filter { states[$0] != .off }
            .map { mod in
                states[mod] == .locked ? "\(mod.symbol)锁" : mod.symbol
            }
            .joined(separator: " ")
    }

    var activeHintText: String {
        let armed = StickyModifier.allCases.filter { states[$0] == .armed }.map(\.symbol).joined()
        let locked = StickyModifier.allCases.filter { states[$0] == .locked }.map(\.symbol).joined()
        if !locked.isEmpty && !armed.isEmpty {
            return "锁定 \(locked) · 单次 \(armed)"
        } else if !locked.isEmpty {
            return "已锁定：\(locked)（再点或清除松开）"
        } else if !armed.isEmpty {
            return "已激活：\(armed)（下次按键后自动松开）"
        }
        return ""
    }

    func state(for modifier: StickyModifier) -> ModifierState {
        states[modifier] ?? .off
    }

    func setVisualStateForPreview(_ state: ModifierState, for modifier: StickyModifier) {
        states[modifier] = state
    }

    func toggle(_ modifier: StickyModifier) {
        let current = state(for: modifier)
        let now = Date()
        switch current {
        case .off:
            states[modifier] = .armed
            lastArmedAt[modifier] = now
            syncHIDState(changed: modifier, down: true)
        case .armed:
            if let last = lastArmedAt[modifier], now.timeIntervalSince(last) <= 0.6 {
                states[modifier] = .locked
            } else {
                states[modifier] = .off
                lastArmedAt[modifier] = nil
                syncHIDState(changed: modifier, down: false)
            }
        case .locked:
            states[modifier] = .off
            lastArmedAt[modifier] = nil
            syncHIDState(changed: modifier, down: false)
        }
        updateMonitorsAndTimer()
    }

    func consumeArmedModifiersAfterPanelKey() {
        let armedMods = StickyModifier.allCases.filter { states[$0] == .armed }
        guard !armedMods.isEmpty else { return }
        for mod in armedMods {
            states[mod] = .off
            lastArmedAt[mod] = nil
            syncHIDState(changed: mod, down: false)
        }
        updateMonitorsAndTimer()
    }

    func releaseAll() {
        pendingReleaseWork?.cancel()
        pendingReleaseWork = nil

        let activeMods = StickyModifier.allCases.filter { states[$0] != .off }
        guard !activeMods.isEmpty else {
            updateMonitorsAndTimer()
            return
        }

        for mod in activeMods {
            states[mod] = .off
            lastArmedAt[mod] = nil
            KeySynthesizer.sendModifierChange(keyCode: mod.keyCode, down: false, combinedFlags: [])
        }
        updateMonitorsAndTimer()
    }

    private func syncHIDState(changed: StickyModifier, down: Bool) {
        guard KeySynthesizer.isAccessibilityGranted() else { return }
        KeySynthesizer.sendModifierChange(
            keyCode: changed.keyCode,
            down: down,
            combinedFlags: activeFlags
        )
    }

    private func updateMonitorsAndTimer() {
        if hasArmed {
            installGlobalMonitorIfNeeded()
            restartSafetyTimer()
        } else {
            removeGlobalMonitor()
            safetyTimer?.invalidate()
            safetyTimer = nil
        }
    }

    private func installGlobalMonitorIfNeeded() {
        guard globalMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.keyDown, .leftMouseUp, .rightMouseUp]
        ) { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self, self.hasArmed else { return }
                if event.type == .keyDown && self.modifierKeyCodes.contains(event.keyCode) {
                    return
                }
                self.scheduleArmedRelease()
            }
        }
    }

    private func removeGlobalMonitor() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }

    private func scheduleArmedRelease() {
        pendingReleaseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.consumeArmedModifiersAfterPanelKey()
            }
        }
        pendingReleaseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private func restartSafetyTimer() {
        safetyTimer?.invalidate()
        safetyTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.consumeArmedModifiersAfterPanelKey()
            }
        }
    }
}
