import AppKit
import SwiftUI

enum PanelAnchor {
    case topLeft
    case topRight
}

enum DefaultPlacement {
    case bottomRight
    case rightEdgeCentered
    case leftEdgeCentered
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class NonActivatingPanel: NSPanel {
    static let legacyOriginXKey = "panel.originX"
    static let legacyOriginYKey = "panel.originY"
    static let panelStorageKey = "panel.pos.panel"
    static let singleRailStorageKey = "panel.pos.singleRail"
    static let dualLeftStorageKey = "panel.pos.dualLeft"
    static let dualRightStorageKey = "panel.pos.dualRight"

    private var storageKey: String?
    private var anchor: PanelAnchor = .topRight
    private var moveObserver: NSObjectProtocol?
    private var suppressOriginSave = false

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init<Content: View>(rootView: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 336, height: 420),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true

        let hosting = FirstMouseHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hosting

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.suppressOriginSave else { return }
            self.saveAnchorPosition()
        }
    }

    deinit {
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
    }

    func configureStorage(key: String?, anchor: PanelAnchor) {
        self.storageKey = key
        self.anchor = anchor
    }

    func restorePosition(for size: NSSize, defaultPlacement: DefaultPlacement) {
        let defaults = UserDefaults.standard
        if let key = storageKey {
            let xKey = "\(key).x"
            let yKey = "\(key).y"
            if defaults.object(forKey: xKey) != nil,
               defaults.object(forKey: yKey) != nil {
                let savedX = CGFloat(defaults.double(forKey: xKey))
                let savedY = CGFloat(defaults.double(forKey: yKey))
                let origin = originForAnchor(anchorX: savedX, anchorY: savedY, size: size)
                applyClampedFrame(NSRect(origin: origin, size: size))
                return
            }
            if key == Self.panelStorageKey,
               defaults.object(forKey: Self.legacyOriginXKey) != nil,
               defaults.object(forKey: Self.legacyOriginYKey) != nil {
                let savedRightX = CGFloat(defaults.double(forKey: Self.legacyOriginXKey))
                let savedTopY = CGFloat(defaults.double(forKey: Self.legacyOriginYKey))
                let origin = NSPoint(x: savedRightX - size.width, y: savedTopY - size.height)
                applyClampedFrame(NSRect(origin: origin, size: size))
                return
            }
        }
        resetPosition(for: size, placement: defaultPlacement)
    }

    func resetPosition(for size: NSSize, placement: DefaultPlacement) {
        let visible = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin: NSPoint
        switch placement {
        case .bottomRight:
            let margin: CGFloat = 20
            origin = NSPoint(
                x: visible.maxX - size.width - margin,
                y: visible.minY + margin
            )
        case .rightEdgeCentered:
            let margin: CGFloat = 8
            origin = NSPoint(
                x: visible.maxX - size.width - margin,
                y: visible.midY - size.height / 2
            )
        case .leftEdgeCentered:
            let margin: CGFloat = 8
            origin = NSPoint(
                x: visible.minX + margin,
                y: visible.midY - size.height / 2
            )
        }
        applyClampedFrame(NSRect(origin: origin, size: size))
        saveAnchorPosition()
    }

    func resizeKeepingAnchor(to newSize: NSSize) {
        let currentFrame = frame
        let origin: NSPoint
        switch anchor {
        case .topRight:
            origin = NSPoint(
                x: currentFrame.maxX - newSize.width,
                y: currentFrame.maxY - newSize.height
            )
        case .topLeft:
            origin = NSPoint(
                x: currentFrame.minX,
                y: currentFrame.maxY - newSize.height
            )
        }
        applyClampedFrame(NSRect(origin: origin, size: newSize))
    }

    func maxAvailableHeight() -> CGFloat {
        let visible = targetScreenVisibleFrame(for: frame)
        return max(320, visible.height - 20)
    }

    func applyPanelOpacity(_ opacity: Double) {
        let clamped = DesignTokens.clampedOpacity(opacity)
        alphaValue = CGFloat(clamped)
        invalidateShadow()
    }

    private func originForAnchor(anchorX: CGFloat, anchorY: CGFloat, size: NSSize) -> NSPoint {
        switch anchor {
        case .topRight:
            return NSPoint(x: anchorX - size.width, y: anchorY - size.height)
        case .topLeft:
            return NSPoint(x: anchorX, y: anchorY - size.height)
        }
    }

    private func applyClampedFrame(_ desired: NSRect) {
        let visible = targetScreenVisibleFrame(for: desired)
        let clampedX = min(max(desired.origin.x, visible.minX + 6), max(visible.minX + 6, visible.maxX - desired.width - 6))
        let clampedY = min(max(desired.origin.y, visible.minY + 6), max(visible.minY + 6, visible.maxY - desired.height - 6))
        suppressOriginSave = true
        setFrame(NSRect(x: clampedX, y: clampedY, width: desired.width, height: desired.height), display: true)
        suppressOriginSave = false
        invalidateShadow()
    }

    private func targetScreenVisibleFrame(for rect: NSRect) -> NSRect {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        if let containing = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return containing.visibleFrame
        }
        return (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func saveAnchorPosition() {
        guard let key = storageKey else { return }
        let defaults = UserDefaults.standard
        let xValue: Double = anchor == .topLeft ? Double(frame.minX) : Double(frame.maxX)
        let yValue: Double = Double(frame.maxY)
        defaults.set(xValue, forKey: "\(key).x")
        defaults.set(yValue, forKey: "\(key).y")
    }
}
