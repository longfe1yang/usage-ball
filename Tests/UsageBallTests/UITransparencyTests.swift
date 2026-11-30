import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import UsageBall

@MainActor
@Test func ballWindowBackgroundIsActuallyTransparent() {
    let suiteName = "local.usageball.tests.transparency.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suiteName) else {
        Issue.record("无法创建隔离的测试设置")
        return
    }
    defer {
        defaults.removePersistentDomain(forName: suiteName)
    }

    let store = UsageStore(defaults: defaults)
    let view = BallView(
        store: store,
        onToggleDetails: {},
        onRefresh: {},
        onToggleLaunchAtLogin: { _ in },
        onQuit: {}
    )
    .environment(\.colorScheme, .dark)

    let renderer = ImageRenderer(content: view)
    renderer.proposedSize = ProposedViewSize(width: 72, height: 72)
    renderer.scale = 1

    guard let image = renderer.cgImage else {
        Issue.record("无法渲染悬浮球")
        return
    }

    var pixels = [UInt8](repeating: 0, count: 72 * 72 * 4)
    guard let context = CGContext(
        data: &pixels,
        width: 72,
        height: 72,
        bitsPerComponent: 8,
        bytesPerRow: 72 * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        Issue.record("无法创建像素检查上下文")
        return
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: 72, height: 72))

    func alphaAt(x: Int, y: Int) -> UInt8 {
        pixels[(y * 72 + x) * 4 + 3]
    }

    #expect(alphaAt(x: 0, y: 0) == 0)
    #expect(alphaAt(x: 71, y: 0) == 0)
    #expect(alphaAt(x: 0, y: 71) == 0)
    #expect(alphaAt(x: 71, y: 71) == 0)
    #expect(alphaAt(x: 4, y: 4) == 0)
    #expect(alphaAt(x: 67, y: 4) == 0)

    let visiblePixelCount = stride(from: 3, to: pixels.count, by: 4)
        .reduce(into: 0) { count, index in
            if pixels[index] > 8 {
                count += 1
            }
        }

    // The opaque pastel sphere is visible, while the square panel area around
    // it must remain completely transparent.
    #expect(visiblePixelCount < 3_700)
}

@MainActor
@Test func waterSphereIsEmptyAtZeroAndFilledAtOneHundred() {
    let emptyPixels = renderPixels(
        WaterSphereView(
            remainingPercent: 0,
            skin: .purple,
            isActive: false,
            reduceMotion: true
        )
    )
    let fullPixels = renderPixels(
        WaterSphereView(
            remainingPercent: 100,
            skin: .purple,
            isActive: false,
            reduceMotion: true
        )
    )

    guard let emptyPixels, let fullPixels else {
        Issue.record("无法渲染水位状态")
        return
    }

    let centerAlphaIndex = (36 * 72 + 36) * 4 + 3
    #expect(emptyPixels[centerAlphaIndex] > 245)
    #expect(fullPixels[centerAlphaIndex] > 220)
}

@Test func purpleSkinUsesRequestedThreeColorSeries() {
    #expect(
        BallSkin.purple.colors == [
            SkinColor(hex: "#C8B6E8"),
            SkinColor(hex: "#9B72CF"),
            SkinColor(hex: "#B76CCB")
        ]
    )
    #expect(BallSkin.allCases == [.green, .blue, .purple])
}

@MainActor
private func renderPixels<Content: View>(_ content: Content) -> [UInt8]? {
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: 72, height: 72)
    renderer.scale = 1
    guard let image = renderer.cgImage else {
        return nil
    }

    var pixels = [UInt8](repeating: 0, count: 72 * 72 * 4)
    guard let context = CGContext(
        data: &pixels,
        width: 72,
        height: 72,
        bitsPerComponent: 8,
        bytesPerRow: 72 * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: 72, height: 72))
    return pixels
}
