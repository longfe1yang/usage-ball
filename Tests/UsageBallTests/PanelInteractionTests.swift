import AppKit
import Testing
@testable import UsageBall

@MainActor
@Test func detailsCanReopenWhileUsageUpdatesArePaused() throws {
    _ = NSApplication.shared
    let store = UsageStore()
    let controller = PanelController(store: store)
    defer {
        controller.closeDetails()
        controller.stop()
    }

    // Background mode must only pause reads, never disable the details window.
    #expect(!store.isChatGPTActive)
    controller.toggleDetails()
    let detail = try #require(NSApp.windows.first { $0.title == "用量详情" })
    #expect(detail.isVisible)
    #expect(detail.canBecomeKey)
    #expect(detail.parent != nil)
    #expect(!store.isRefreshing)

    for _ in 0..<3 {
        controller.closeDetails()
        #expect(!detail.isVisible)
        #expect(detail.parent == nil)
        controller.toggleDetails()
        #expect(detail.isVisible)
    }

    // A window hidden by the system must not leave the controller stuck open.
    detail.orderOut(nil)
    controller.toggleDetails()
    #expect(detail.isVisible)
}
