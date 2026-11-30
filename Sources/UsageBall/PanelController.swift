import AppKit
import SwiftUI

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private enum Constants {
        static let ballSize = NSSize(width: 72, height: 72)
        static let detailSize = NSSize(width: 360, height: 520)
        static let screenMargin: CGFloat = 14
        static let panelGap: CGFloat = 12
    }

    private let store: UsageStore
    private let ballPanel: NSPanel
    private let detailPanel: NSPanel
    private var snapWorkItem: DispatchWorkItem?
    private var isSnapping = false
    private var isDraggingBall = false
    private var ballMouseMonitor: Any?
    private var ballMouseDown: NSEvent?

    init(store: UsageStore) {
        self.store = store
        ballPanel = Self.makePanel(
            size: Constants.ballSize,
            level: .floating,
            nonactivating: true
        )
        detailPanel = Self.makePanel(
            size: Constants.detailSize,
            level: .floating,
            nonactivating: true
        )
        super.init()

        configureBallPanel()
        configureDetailPanel()
        installBallMouseMonitor()
    }

    func stop() {
        if let ballMouseMonitor {
            NSEvent.removeMonitor(ballMouseMonitor)
            self.ballMouseMonitor = nil
        }
        snapWorkItem?.cancel()
    }

    func showBall() {
        restoreBallPosition()
        ballPanel.orderFrontRegardless()
    }

    func toggleDetails() {
        if detailPanel.isVisible && detailPanel.isOnActiveSpace {
            closeDetails()
        } else {
            positionDetailPanel()
            if detailPanel.parent !== ballPanel {
                ballPanel.addChildWindow(detailPanel, ordered: .above)
            }
            detailPanel.makeKeyAndOrderFront(nil)
            detailPanel.orderFrontRegardless()
            Task {
                await store.refresh()
            }
        }
    }

    func closeDetails() {
        ballPanel.removeChildWindow(detailPanel)
        detailPanel.orderOut(nil)
    }

    func windowDidMove(_ notification: Notification) {
        guard
            let window = notification.object as? NSWindow,
            window === ballPanel,
            !isSnapping,
            !isDraggingBall
        else {
            return
        }

        snapWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.snapBallToEdge()
            }
        }
        snapWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: workItem)
    }

    private func configureBallPanel() {
        ballPanel.delegate = self
        ballPanel.isMovableByWindowBackground = true
        ballPanel.hasShadow = false

        let view = BallView(
            store: store,
            onToggleDetails: { [weak self] in self?.toggleDetails() },
            onRefresh: { [weak self] in
                guard let self else { return }
                Task { await self.store.refresh() }
            },
            onToggleLaunchAtLogin: { [weak self] enabled in
                self?.store.setLaunchAtLogin(enabled)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        let hostingView = FirstMouseHostingView(rootView: view)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.isOpaque = false
        ballPanel.contentView = hostingView
        ballPanel.contentView?.wantsLayer = true
        ballPanel.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        ballPanel.contentView?.layer?.isOpaque = false
    }

    private func configureDetailPanel() {
        detailPanel.title = "用量详情"
        detailPanel.hasShadow = true
        detailPanel.contentView = FirstMouseHostingView(
            rootView: DetailView(
                store: store,
                onClose: { [weak self] in self?.closeDetails() },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
    }

    private func installBallMouseMonitor() {
        ballMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                self?.handleBallMouseEvent(event) ?? false
            }
            return consumed ? nil : event
        }
    }

    private func handleBallMouseEvent(_ event: NSEvent) -> Bool {
        guard event.window === ballPanel else { return false }
        switch event.type {
        case .leftMouseDown:
            let point = event.locationInWindow
            let center = NSPoint(x: Constants.ballSize.width / 2, y: Constants.ballSize.height / 2)
            guard hypot(point.x - center.x, point.y - center.y) <= Constants.ballSize.width / 2 else {
                return false
            }
            snapWorkItem?.cancel()
            ballMouseDown = event
            return true
        case .leftMouseDragged:
            guard let mouseDown = ballMouseDown else { return false }
            if !isDraggingBall {
                // Only enter AppKit's native drag handling after a drag event.
                // Never interpret the return from performDrag as a click.
                isDraggingBall = true
                ballPanel.performDrag(with: mouseDown)
                ballMouseDown = nil
                isDraggingBall = false
                snapBallToEdge()
            }
            return true
        case .leftMouseUp:
            guard let mouseDown = ballMouseDown else { return false }
            ballMouseDown = nil
            if !isDraggingBall {
                let start = mouseDown.locationInWindow
                let end = event.locationInWindow
                if hypot(end.x - start.x, end.y - start.y) < 3 {
                    toggleDetails()
                }
            }
            return true
        default:
            return false
        }
    }

    private static func makePanel(
        size: NSSize,
        level: NSWindow.Level,
        nonactivating: Bool
    ) -> NSPanel {
        var styleMask: NSWindow.StyleMask = [.borderless]
        if nonactivating {
            styleMask.insert(.nonactivatingPanel)
        }

        let panel = UsagePanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        panel.level = level
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary
        ]
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    private func restoreBallPosition() {
        let defaults = UserDefaults.standard
        if
            defaults.object(forKey: "ball.origin.x") != nil,
            defaults.object(forKey: "ball.origin.y") != nil
        {
            let origin = NSPoint(
                x: defaults.double(forKey: "ball.origin.x"),
                y: defaults.double(forKey: "ball.origin.y")
            )
            let frame = NSRect(origin: origin, size: Constants.ballSize)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
                ballPanel.setFrameOrigin(origin)
                return
            }
        }

        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return
        }
        let visible = screen.visibleFrame
        ballPanel.setFrameOrigin(
            NSPoint(
                x: visible.maxX - Constants.ballSize.width - 22,
                y: visible.maxY - Constants.ballSize.height - 86
            )
        )
    }

    private func snapBallToEdge() {
        guard let screen = screenContainingBall() else {
            saveBallPosition()
            return
        }

        let visible = screen.visibleFrame
        var origin = ballPanel.frame.origin
        let leftX = visible.minX + Constants.screenMargin
        let rightX = visible.maxX - Constants.ballSize.width - Constants.screenMargin
        origin.x = abs(origin.x - leftX) <= abs(origin.x - rightX) ? leftX : rightX
        origin.y = min(
            max(origin.y, visible.minY + Constants.screenMargin),
            visible.maxY - Constants.ballSize.height - Constants.screenMargin
        )

        isSnapping = true
        ballPanel.setFrameOrigin(origin)
        isSnapping = false
        saveBallPosition()

        if detailPanel.isVisible {
            positionDetailPanel()
        }
    }

    private func positionDetailPanel() {
        guard let screen = screenContainingBall() else {
            return
        }
        let visible = screen.visibleFrame
        let ballFrame = ballPanel.frame

        let roomOnRight = visible.maxX - ballFrame.maxX
        let x: CGFloat
        if roomOnRight >= Constants.detailSize.width + Constants.panelGap {
            x = ballFrame.maxX + Constants.panelGap
        } else {
            x = ballFrame.minX - Constants.detailSize.width - Constants.panelGap
        }

        let preferredY = ballFrame.midY - Constants.detailSize.height / 2
        let y = min(
            max(preferredY, visible.minY + Constants.screenMargin),
            visible.maxY - Constants.detailSize.height - Constants.screenMargin
        )
        detailPanel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func screenContainingBall() -> NSScreen? {
        let center = NSPoint(x: ballPanel.frame.midX, y: ballPanel.frame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
            ?? ballPanel.screen
            ?? NSScreen.main
    }

    private func saveBallPosition() {
        let origin = ballPanel.frame.origin
        UserDefaults.standard.set(Double(origin.x), forKey: "ball.origin.x")
        UserDefaults.standard.set(Double(origin.y), forKey: "ball.origin.y")
    }
}

// Receive the first click while another app is active without activating the
// usage-ball app. This also keeps the foreground-only refresh policy intact.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class UsagePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
