import AppKit
import SwiftUI

enum PanelAnchor: String {
    case topLeft = "left"
    case topRight = "right"
}

enum DefaultPlacement {
    case bottomRight
    case rightEdgeCentered
    case leftEdgeCentered
}

enum HorizontalSnapEdge: Equatable {
    case left
    case right
}

enum VerticalSnapEdge: Equatable {
    case top
    case bottom
}

struct SnapResult: Equatable {
    let frame: NSRect
    let anchor: PanelAnchor
    let snappedHorizontal: HorizontalSnapEdge?
    let snappedVertical: VerticalSnapEdge?
    let didSnap: Bool
    let feedbackText: String?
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

    static let edgeInset: CGFloat = 8
    static let snapThreshold: CGFloat = 72

    var autoEdgeSnapEnabled: Bool = true
    var onSnapFeedback: ((String) -> Void)?

    private var storageKey: String?
    private var anchor: PanelAnchor = .topRight
    private var moveObserver: NSObjectProtocol?
    private var suppressOriginSave = false
    private var isDraggingInteractively = false
    private var didHandleCustomDrag = false
    private var pendingBackgroundDragStartOrigin: NSPoint?
    private var activeSnapToken: Int = 0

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
            guard let self, !self.suppressOriginSave, !self.isDraggingInteractively else { return }
            self.saveAnchorPosition()
        }
    }

    deinit {
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
    }

    static func computeSnappedFrame(
        desired: NSRect,
        visible: NSRect,
        autoEdgeSnap: Bool,
        edgeInset: CGFloat = NonActivatingPanel.edgeInset,
        snapThreshold: CGFloat = NonActivatingPanel.snapThreshold
    ) -> SnapResult {
        let minXBound = visible.minX + edgeInset
        let maxXBound = max(minXBound, visible.maxX - desired.width - edgeInset)
        let minYBound = visible.minY + edgeInset
        let maxYBound = max(minYBound, visible.maxY - desired.height - edgeInset)

        var targetX = min(max(desired.origin.x, minXBound), maxXBound)
        var targetY = min(max(desired.origin.y, minYBound), maxYBound)

        var snappedH: HorizontalSnapEdge?
        var snappedV: VerticalSnapEdge?

        if autoEdgeSnap {
            let distLeft = desired.minX - visible.minX
            let distRight = visible.maxX - desired.maxX
            let canSnapLeft = distLeft <= snapThreshold
            let canSnapRight = distRight <= snapThreshold

            if canSnapLeft && canSnapRight {
                if distLeft <= distRight {
                    targetX = minXBound
                    snappedH = .left
                } else {
                    targetX = maxXBound
                    snappedH = .right
                }
            } else if canSnapLeft {
                targetX = minXBound
                snappedH = .left
            } else if canSnapRight {
                targetX = maxXBound
                snappedH = .right
            }

            let distTop = visible.maxY - desired.maxY
            let distBottom = desired.minY - visible.minY
            let canSnapTop = distTop <= snapThreshold
            let canSnapBottom = distBottom <= snapThreshold

            if canSnapTop && canSnapBottom {
                if distTop <= distBottom {
                    targetY = maxYBound
                    snappedV = .top
                } else {
                    targetY = minYBound
                    snappedV = .bottom
                }
            } else if canSnapTop {
                targetY = maxYBound
                snappedV = .top
            } else if canSnapBottom {
                targetY = minYBound
                snappedV = .bottom
            }
        }

        let targetRect = NSRect(x: targetX, y: targetY, width: desired.width, height: desired.height)

        let anchor: PanelAnchor
        if snappedH == .left {
            anchor = .topLeft
        } else if snappedH == .right {
            anchor = .topRight
        } else {
            anchor = targetRect.midX < visible.midX ? .topLeft : .topRight
        }

        let distance = hypot(targetX - desired.origin.x, targetY - desired.origin.y)
        let didSnap = autoEdgeSnap && (snappedH != nil || snappedV != nil) && distance >= 3

        let feedbackText: String?
        if didSnap {
            if snappedH != nil && snappedV != nil {
                feedbackText = "贴角吸附"
            } else if snappedH == .left {
                feedbackText = "靠左吸附"
            } else if snappedH == .right {
                feedbackText = "靠右吸附"
            } else if snappedV == .top {
                feedbackText = "靠顶吸附"
            } else if snappedV == .bottom {
                feedbackText = "靠底吸附"
            } else {
                feedbackText = nil
            }
        } else {
            feedbackText = nil
        }

        return SnapResult(
            frame: targetRect,
            anchor: anchor,
            snappedHorizontal: snappedH,
            snappedVertical: snappedV,
            didSnap: didSnap,
            feedbackText: feedbackText
        )
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            didHandleCustomDrag = false
            pendingBackgroundDragStartOrigin = frame.origin
        }
        super.sendEvent(event)
        if event.type == .leftMouseUp {
            let startOrigin = pendingBackgroundDragStartOrigin
            pendingBackgroundDragStartOrigin = nil
            if !didHandleCustomDrag, let startOrigin {
                let movedDistance = hypot(frame.origin.x - startOrigin.x, frame.origin.y - startOrigin.y)
                if movedDistance > 1 {
                    finishInteractiveDrag()
                }
            }
            didHandleCustomDrag = false
        }
    }

    func markCustomDragHandled() {
        didHandleCustomDrag = true
    }

    func beginInteractiveDrag() {
        activeSnapToken += 1
        didHandleCustomDrag = true
        isDraggingInteractively = true
        suppressOriginSave = true
    }

    func moveInteractively(to origin: NSPoint) {
        setFrameOrigin(origin)
    }

    func cancelInteractiveDrag() {
        isDraggingInteractively = false
        suppressOriginSave = false
    }

    func finishInteractiveDrag() {
        isDraggingInteractively = false
        let currentFrame = frame
        let visible = targetScreenVisibleFrame(for: currentFrame)
        let result = Self.computeSnappedFrame(
            desired: currentFrame,
            visible: visible,
            autoEdgeSnap: autoEdgeSnapEnabled
        )
        anchor = result.anchor

        let distance = hypot(result.frame.origin.x - currentFrame.origin.x, result.frame.origin.y - currentFrame.origin.y)
        let token = activeSnapToken + 1
        activeSnapToken = token

        if distance > 1 {
            let duration: TimeInterval = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.0 : 0.18
            suppressOriginSave = true
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                context.allowsImplicitAnimation = true
                animator().setFrame(result.frame, display: true)
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.activeSnapToken == token else { return }
                    self.suppressOriginSave = false
                    self.saveAnchorPosition()
                    self.invalidateShadow()
                }
            })
        } else {
            suppressOriginSave = true
            setFrame(result.frame, display: true)
            suppressOriginSave = false
            saveAnchorPosition()
            invalidateShadow()
        }

        if result.didSnap, let text = result.feedbackText {
            onSnapFeedback?(text)
        }
    }

    func ensureOnScreen() {
        guard isVisible else { return }
        applyClampedFrame(frame)
        saveAnchorPosition()
    }

    func configureStorage(key: String?, anchor: PanelAnchor) {
        self.storageKey = key
        self.anchor = anchor
    }

    func restorePosition(for size: NSSize, defaultPlacement: DefaultPlacement) {
        let defaults = UserDefaults.standard
        if let key = storageKey {
            if let rawAnchor = defaults.string(forKey: "\(key).anchor"),
               let savedAnchor = PanelAnchor(rawValue: rawAnchor) {
                self.anchor = savedAnchor
            }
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
            origin = NSPoint(
                x: visible.maxX - size.width - Self.edgeInset,
                y: visible.midY - size.height / 2
            )
        case .leftEdgeCentered:
            origin = NSPoint(
                x: visible.minX + Self.edgeInset,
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
        let minX = visible.minX + Self.edgeInset
        let maxX = max(minX, visible.maxX - desired.width - Self.edgeInset)
        let minY = visible.minY + Self.edgeInset
        let maxY = max(minY, visible.maxY - desired.height - Self.edgeInset)
        let clampedX = min(max(desired.origin.x, minX), maxX)
        let clampedY = min(max(desired.origin.y, minY), maxY)
        suppressOriginSave = true
        setFrame(NSRect(x: clampedX, y: clampedY, width: desired.width, height: desired.height), display: true)
        suppressOriginSave = false
        invalidateShadow()
    }

    private func targetScreenVisibleFrame(for rect: NSRect) -> NSRect {
        let screens = NSScreen.screens
        if !screens.isEmpty {
            var bestScreen: NSScreen?
            var bestArea: CGFloat = 0
            for candidate in screens {
                let intersection = candidate.frame.intersection(rect)
                if !intersection.isNull {
                    let area = intersection.width * intersection.height
                    if area > bestArea {
                        bestArea = area
                        bestScreen = candidate
                    }
                }
            }
            if let bestScreen {
                return bestScreen.visibleFrame
            }

            let center = NSPoint(x: rect.midX, y: rect.midY)
            if let nearest = screens.min(by: { a, b in
                let da = hypot(center.x - a.frame.midX, center.y - a.frame.midY)
                let db = hypot(center.x - b.frame.midX, center.y - b.frame.midY)
                return da < db
            }) {
                return nearest.visibleFrame
            }
        }
        return (screen ?? NSScreen.main ?? screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func saveAnchorPosition() {
        guard let key = storageKey else { return }
        let defaults = UserDefaults.standard
        let xValue: Double = anchor == .topLeft ? Double(frame.minX) : Double(frame.maxX)
        let yValue: Double = Double(frame.maxY)
        defaults.set(xValue, forKey: "\(key).x")
        defaults.set(yValue, forKey: "\(key).y")
        defaults.set(anchor.rawValue, forKey: "\(key).anchor")
    }
}

final class DragHandleNSView: NSView {
    var onTap: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? NonActivatingPanel else {
            super.mouseDown(with: event)
            return
        }

        panel.markCustomDragHandled()

        let startMouse = NSEvent.mouseLocation
        let startOrigin = panel.frame.origin
        let dragThreshold: CGFloat = onTap == nil ? 1.0 : 4.0
        var didDrag = false
        var receivedMouseUp = false

        NSCursor.closedHand.push()
        defer { NSCursor.pop() }

        panel.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { trackedEvent, stop in
            guard let trackedEvent else { return }
            let currentMouse = NSEvent.mouseLocation
            let dx = currentMouse.x - startMouse.x
            let dy = currentMouse.y - startMouse.y

            switch trackedEvent.type {
            case .leftMouseDragged:
                if !didDrag && hypot(dx, dy) >= dragThreshold {
                    didDrag = true
                    panel.beginInteractiveDrag()
                }
                if didDrag {
                    panel.moveInteractively(to: NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
                }
            case .leftMouseUp:
                receivedMouseUp = true
                if didDrag {
                    panel.moveInteractively(to: NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
                    panel.finishInteractiveDrag()
                } else {
                    self.onTap?()
                }
                stop.pointee = true
            default:
                break
            }
        }

        if !receivedMouseUp && didDrag {
            panel.finishInteractiveDrag()
        }
    }
}

private struct WindowDragOverlayRepresentable: NSViewRepresentable {
    var onTap: (() -> Void)?

    func makeNSView(context: Context) -> DragHandleNSView {
        let view = DragHandleNSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.onTap = onTap
        return view
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {
        nsView.onTap = onTap
    }
}

struct WindowDragOverlay: View {
    var onTap: (() -> Void)? = nil
    @Environment(\.isPreviewRender) private var isPreviewRender

    var body: some View {
        if isPreviewRender {
            EmptyView()
        } else {
            WindowDragOverlayRepresentable(onTap: onTap)
        }
    }
}
