import Foundation
import Testing
@testable import UsageBall

@Test func remainingPercentIsClamped() {
    let normal = LimitBucket(
        id: "normal",
        limitID: "codex",
        title: "Test",
        windowRole: "primary",
        usedPercent: 32,
        resetsAt: nil,
        windowDurationMinutes: 300
    )
    #expect(normal.remainingPercent == 68)

    let over = LimitBucket(
        id: "over",
        limitID: "codex",
        title: "Test",
        windowRole: "primary",
        usedPercent: 140,
        resetsAt: nil,
        windowDurationMinutes: 300
    )
    #expect(over.remainingPercent == 0)
}

@Test func severityThresholds() {
    #expect(UsageSeverity.forRemainingPercent(100) == .healthy)
    #expect(UsageSeverity.forRemainingPercent(70) == .healthy)
    #expect(UsageSeverity.forRemainingPercent(69) == .normal)
    #expect(UsageSeverity.forRemainingPercent(40) == .normal)
    #expect(UsageSeverity.forRemainingPercent(39) == .warning)
    #expect(UsageSeverity.forRemainingPercent(20) == .warning)
    #expect(UsageSeverity.forRemainingPercent(19) == .critical)
    #expect(UsageSeverity.forRemainingPercent(0) == .critical)
}

@Test func tightestBucketWins() {
    let healthy = LimitBucket(
        id: "week",
        limitID: "codex",
        title: "Week",
        windowRole: "primary",
        usedPercent: 10,
        resetsAt: nil,
        windowDurationMinutes: 10_080
    )
    let tight = LimitBucket(
        id: "session",
        limitID: "codex",
        title: "Session",
        windowRole: "secondary",
        usedPercent: 77,
        resetsAt: nil,
        windowDurationMinutes: 300
    )
    let snapshot = UsageSnapshot(
        buckets: [healthy, tight],
        resetCredits: .empty,
        planType: "plus",
        fetchedAt: .now
    )
    #expect(snapshot.tightestBucket?.id == "session")
}

@Test func fiveHourAndSevenDayBucketsAreSelectedIndependently() {
    let fiveHour = LimitBucket(
        id: "five-hour",
        limitID: "codex",
        title: "5 hour",
        windowRole: "primary",
        usedPercent: 4,
        resetsAt: nil,
        windowDurationMinutes: 300
    )
    let week = LimitBucket(
        id: "week",
        limitID: "codex",
        title: "week",
        windowRole: "secondary",
        usedPercent: 17,
        resetsAt: nil,
        windowDurationMinutes: 10_080
    )
    let snapshot = UsageSnapshot(
        buckets: [week, fiveHour],
        resetCredits: .empty,
        planType: "plus",
        fetchedAt: .now
    )

    #expect(snapshot.fiveHourBucket?.remainingPercent == 96)
    #expect(snapshot.sevenDayBucket?.remainingPercent == 83)
    #expect(snapshot.tightestBucket?.id == "week")
}

@Test func countdownFormatting() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(CountdownFormatter.string(until: now.addingTimeInterval(90), now: now) == "1分钟后")
    #expect(CountdownFormatter.string(until: now.addingTimeInterval(7_500), now: now) == "2小时5分钟后")
    #expect(CountdownFormatter.string(until: now.addingTimeInterval(90_000), now: now) == "1天1小时后")
}

@Test func recognizesSupportedChatGPTApplications() {
    #expect(ChatGPTActivityPolicy.isChatGPT(bundleIdentifier: "com.openai.codex"))
    #expect(ChatGPTActivityPolicy.isChatGPT(bundleIdentifier: "com.openai.chat"))
    #expect(!ChatGPTActivityPolicy.isChatGPT(bundleIdentifier: "com.apple.finder"))
    #expect(!ChatGPTActivityPolicy.isChatGPT(bundleIdentifier: nil))
}

@MainActor
@Test func locatesNewAndLegacyBundledCodexPaths() {
    let appURL = URL(fileURLWithPath: "/Applications/ChatGPT.app")
    let candidates = CodexExecutableLocator.bundledCandidateURLs(for: appURL)

    #expect(
        candidates.map(\.path) == [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex"
        ]
    )
    #expect(CodexExecutableLocator.supportedBundleIdentifiers.contains("com.openai.codex"))
    #expect(CodexExecutableLocator.supportedBundleIdentifiers.contains("com.openai.chat"))
}
