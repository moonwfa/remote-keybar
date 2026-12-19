import AppKit
import SwiftUI

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class NonActivatingPanel: NSPanel {
    private static let originXKey = "panel.originX"
    private static let originYKey = "panel.originY"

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
            self.saveTopRightCorner()
        }
    }

    deinit {
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
    }

    func restoreInitialPosition(for size: NSSize) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.originXKey) != nil,
           defaults.object(forKey: Self.originYKey) != nil {
            let savedRightX = CGFloat(defaults.double(forKey: Self.originXKey))
            let savedTopY = CGFloat(defaults.double(forKey: Self.originYKey))
            let origin = NSPoint(x: savedRightX - size.width, y: savedTopY - size.height)
            applyClampedFrame(NSRect(origin: origin, size: size))
        } else {
            resetToBottomRight(for: size)
        }
    }

    func resetToBottomRight(for size: NSSize) {
        let visible = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 20
        let origin = NSPoint(
            x: visible.maxX - size.width - margin,
            y: visible.minY + margin
        )
        applyClampedFrame(NSRect(origin: origin, size: size))
        saveTopRightCorner()
    }

    func resizeKeepingTopRight(to newSize: NSSize) {
        let currentFrame = frame
        let topRightX = currentFrame.maxX
        let topRightY = currentFrame.maxY
        let targetFrame = NSRect(
            x: topRightX - newSize.width,
            y: topRightY - newSize.height,
            width: newSize.width,
            height: newSize.height
        )
        applyClampedFrame(targetFrame)
    }

    private func applyClampedFrame(_ desired: NSRect) {
        let visible = targetScreenVisibleFrame(for: desired)
        let clampedX = min(max(desired.origin.x, visible.minX + 6), max(visible.minX + 6, visible.maxX - desired.width - 6))
        let clampedY = min(max(desired.origin.y, visible.minY + 6), max(visible.minY + 6, visible.maxY - desired.height - 6))
        suppressOriginSave = true
        setFrame(NSRect(x: clampedX, y: clampedY, width: desired.width, height: desired.height), display: true)
        suppressOriginSave = false
    }

    private func targetScreenVisibleFrame(for rect: NSRect) -> NSRect {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        if let containing = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return containing.visibleFrame
        }
        return (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func saveTopRightCorner() {
        let defaults = UserDefaults.standard
        defaults.set(Double(frame.maxX), forKey: Self.originXKey)
        defaults.set(Double(frame.maxY), forKey: Self.originYKey)
    }
}
