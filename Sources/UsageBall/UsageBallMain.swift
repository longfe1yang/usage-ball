import AppKit
import Foundation

@main
@MainActor
struct UsageBallLauncher {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = UsageStore()
    private var panelController: PanelController?
    private var workspaceObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = PanelController(store: store)
        self.panelController = panelController
        panelController.showBall()
        updateForegroundApplication()
        store.start()

        if ProcessInfo.processInfo.arguments.contains("--show-details") {
            panelController.toggleDetails()
        }

        let activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication
            Task { @MainActor in
                self?.updateForegroundApplication(application)
            }
        }

        let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateForegroundApplication()
            }
        }
        workspaceObservers = [activationObserver, wakeObserver]
    }

    func applicationWillTerminate(_ notification: Notification) {
        panelController?.stop()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        store.stop()
    }

    private func updateForegroundApplication(
        _ application: NSRunningApplication? = NSWorkspace.shared.frontmostApplication
    ) {
        store.setForegroundApplication(bundleIdentifier: application?.bundleIdentifier)
    }
}
