import Foundation
import Testing
@testable import UsageBall

@Test func detectsForegroundProvider() {
    #expect(UsageProvider.foreground(bundleIdentifier: "com.openai.chat") == .chatGPT)
    #expect(UsageProvider.foreground(bundleIdentifier: "com.openai.codex") == .chatGPT)
    #expect(UsageProvider.foreground(bundleIdentifier: "com.google.antigravity") == .antigravity)
    #expect(UsageProvider.foreground(bundleIdentifier: "com.apple.finder") == nil)
    #expect(UsageProvider.foreground(bundleIdentifier: nil) == nil)
}

@Test func parsesGroupedAntigravityQuotaAndExhaustedWindows() throws {
    let data = Data(#"""
    {"response":{"groups":[{"displayName":"Gemini Models","buckets":[
      {"bucketId":"session","displayName":"基础额度","window":"5 hours","remainingFraction":0.73,"resetTime":"2026-11-24T10:00:00.123Z"},
      {"bucketId":"weekly","displayName":"周额度","window":"weekly","remainingFraction":0,"resetTime":{"seconds":"1795608000"}},
      {"bucketId":"credits","remainingAmount":"100"},
      {"bucketId":"disabled","remainingFraction":0.1,"disabled":true}
    ]},{"displayName":"Claude and GPT Models","buckets":[
      {"bucketId":"claude-session","displayName":"5h","window":"5 hours","remainingFraction":0.12},
      {"bucketId":"claude-weekly","displayName":"weekly","window":"weekly","remainingFraction":0.25}
    ]}],"buckets":[{"bucketId":"deprecated","remainingFraction":1}]}}
    """#.utf8)
    let snapshot = try AntigravityQuotaParser.parse(data)
    #expect(snapshot.buckets.count == 2)
    #expect(snapshot.visibleBuckets.count == 2)
    #expect(snapshot.buckets.allSatisfy { $0.title.localizedCaseInsensitiveContains("gemini") })
    #expect(snapshot.fiveHourBucket?.remainingPercent == 73)
    #expect(snapshot.sevenDayBucket?.remainingPercent == 0)
    #expect(snapshot.tightestBucket?.id.contains("weekly") == true)
    #expect(snapshot.fiveHourBucket?.resetsAt != nil)
    #expect(snapshot.sevenDayBucket?.resetsAt == Date(timeIntervalSince1970: 1_795_608_000))
    #expect(snapshot.resetCredits.availableCount == 0)
}

@Test func parsesUserStatusQuotaWithoutInventingMissingQuota() throws {
    let now = Date(timeIntervalSince1970: 1_764_046_800) // 2025-11-25T05:00:00Z
    let data = Data(#"""
    {"userStatus":{"userTier":{"name":"Google AI Pro"},"cascadeModelConfigData":{"clientModelConfigs":[
      {"label":"Gemini 4 Neon (High)","modelId":"gemini-4-neon-high","quotaInfo":{"remainingFraction":1.0,"resetTime":"2025-11-25T09:54:00Z"}},
      {"label":"Gemini 4 Neon (XHigh)","modelId":"gemini-4-neon-xhigh","quotaInfo":{"remainingFraction":0.29,"resetTime":"2025-11-25T09:54:00Z"}},
      {"label":"Gemini Flash","modelId":"gemini-flash","quotaInfo":{"resetTime":"2025-11-25T09:54:00Z"}},
      {"label":"Claude","modelId":"claude","quotaInfo":{"remainingFraction":0.1}},
      {"label":"No quota"},
      {"label":"Unavailable","disabled":true,"quotaInfo":{"remainingFraction":1}}
    ]}}}
    """#.utf8)
    let snapshot = try AntigravityQuotaParser.parse(data, now: now)
    #expect(snapshot.planType == "Google AI Pro")
    #expect(snapshot.buckets.count == 1)
    #expect(snapshot.buckets[0].remainingPercent == 0)
    #expect(snapshot.buckets[0].title == "Gemini 模型 · 5 小时额度")
    #expect(snapshot.fiveHourBucket?.remainingPercent == 0)
    #expect(snapshot.buckets[0].resetsAt != nil)
}

@Test func supportsSnakeCaseAndClampsAntigravityFraction() throws {
    let highOnly = try AntigravityQuotaParser.parse(Data(#"""
    {"client_model_configs":[
      {"model_id":"gemini_high","label":"Gemini High","quota_info":{"remaining_fraction":2}},
      {"model_id":"claude_low","label":"Claude Low","quota_info":{"remaining_fraction":0.05}},
      {"model_id":"gemini_invalid","quota_info":{"remaining_fraction":"NaN"}},
      {"model_id":"gemini_bool","quota_info":{"remaining_fraction":true}}
    ]}
    """#.utf8))
    #expect(highOnly.buckets.count == 1)
    #expect(highOnly.buckets[0].remainingPercent == 100)

    let lowClamped = try AntigravityQuotaParser.parse(Data(#"""
    {"client_model_configs":[
      {"model_id":"gemini_high","label":"Gemini High","quota_info":{"remaining_fraction":2}},
      {"model_id":"gemini_low","label":"Gemini Low","quota_info":{"remaining_fraction":-1}}
    ]}
    """#.utf8))
    #expect(lowClamped.buckets.count == 1)
    #expect(lowClamped.buckets[0].remainingPercent == 0)
}

@Test func legacyCachedPerModelAntigravitySnapshotCollapsesToSingleSummary() {
    let now = Date(timeIntervalSince1970: 1_796_347_070)
    let reset = now.addingTimeInterval(4 * 3_600 + 54 * 60)
    let models = [
        "Gemini 4 Neon (High)",
        "Gemini 4 Neon (XHigh)",
        "Gemini 4 Neon (Medium)",
        "Gemini 4 Neon (Low)",
        "Gemini 4 Carbon (Medium)"
    ].enumerated().map { index, name in
        LimitBucket(
            id: "antigravity:model:m\(index)",
            limitID: "antigravity",
            title: name,
            windowRole: "primary",
            usedPercent: 0,
            resetsAt: reset,
            windowDurationMinutes: nil
        )
    }

    let snapshot = UsageSnapshot(
        buckets: models,
        resetCredits: .empty,
        planType: "Google AI Pro",
        fetchedAt: now
    )

    #expect(snapshot.visibleBuckets.count == 1)
    #expect(snapshot.visibleBuckets[0].displayTitle == "Gemini 模型 · 5 小时额度")
    #expect(snapshot.fiveHourBucket?.remainingPercent == 100)
}

@Test func legacyCachedAntigravitySnapshotHidesClaudeAndGPTBuckets() {
    let geminiWeekly = LimitBucket(
        id: "antigravity:group-0:weekly",
        limitID: "antigravity",
        title: "Gemini Models · Weekly limit remaining · weekly",
        windowRole: "primary",
        usedPercent: 0,
        resetsAt: nil,
        windowDurationMinutes: 10_080
    )
    let geminiFiveHour = LimitBucket(
        id: "antigravity:group-0:five-hour",
        limitID: "antigravity",
        title: "Gemini Models · Five hour limit remaining · 5h",
        windowRole: "primary",
        usedPercent: 0,
        resetsAt: nil,
        windowDurationMinutes: 300
    )
    let claudeWeekly = LimitBucket(
        id: "antigravity:group-1:weekly",
        limitID: "antigravity",
        title: "Claude and GPT Models · Weekly limit remaining · weekly",
        windowRole: "primary",
        usedPercent: 21,
        resetsAt: nil,
        windowDurationMinutes: 10_080
    )
    let claudeFiveHour = LimitBucket(
        id: "antigravity:group-1:five-hour",
        limitID: "antigravity",
        title: "Claude and GPT Models · Five hour limit remaining · 5h",
        windowRole: "primary",
        usedPercent: 80,
        resetsAt: nil,
        windowDurationMinutes: 300
    )

    let snapshot = UsageSnapshot(
        buckets: [geminiWeekly, geminiFiveHour, claudeWeekly, claudeFiveHour],
        resetCredits: .empty,
        planType: "Google AI Pro",
        fetchedAt: .now
    )

    #expect(snapshot.visibleBuckets.map(\.id) == [geminiWeekly.id, geminiFiveHour.id])
    #expect(snapshot.fiveHourBucket?.remainingPercent == 100)
    #expect(snapshot.sevenDayBucket?.remainingPercent == 100)
    #expect(snapshot.tightestBucket?.id == geminiFiveHour.id)
}

@Test func emptyOrAmountOnlyQuotaDoesNotPretendToBeFull() {
    for text in ["{}", #"{"response":{"groups":[]}}"#,
                 #"{"buckets":[{"bucketId":"credits","remainingAmount":"100"}]}"#] {
        #expect(throws: AntigravityClientError.self) {
            try AntigravityQuotaParser.parse(Data(text.utf8))
        }
    }
}

@Test func validatesDaemonMetadata() throws {
    func connection(_ text: String) throws -> AntigravityConnection {
        try JSONDecoder().decode(AntigravityConnection.self, from: Data(text.utf8))
    }
    #expect(try connection(#"{"pid":123,"httpPort":50000,"csrfToken":"local-only"}"#).isValid)
    #expect(try !connection(#"{"pid":0,"httpPort":50000,"csrfToken":"local-only"}"#).isValid)
    #expect(try !connection(#"{"pid":123,"httpPort":80,"csrfToken":"local-only"}"#).isValid)
    #expect(try !connection(#"{"pid":123,"httpPort":70000,"csrfToken":"local-only"}"#).isValid)
    #expect(try !connection(#"{"pid":123,"httpPort":50000,"csrfToken":""}"#).isValid)
    #expect(try !connection(#"{"pid":123,"httpPort":50000,"csrfToken":"injected\nheader"}"#).isValid)
}

private actor PendingUsageReads {
    private var pending: [UsageProvider: [CheckedContinuation<UsageSnapshot, any Error>]] = [:]
    func read(_ provider: UsageProvider) async throws -> UsageSnapshot {
        try await withCheckedThrowingContinuation { pending[provider, default: []].append($0) }
    }
    func count(_ provider: UsageProvider) -> Int { pending[provider]?.count ?? 0 }
    func finish(_ provider: UsageProvider, _ result: Result<UsageSnapshot, any Error>) {
        guard pending[provider]?.isEmpty == false else { return }
        let continuation = pending[provider]!.removeFirst()
        continuation.resume(with: result)
    }
}

private func sampleUsage(_ title: String, used: Int) -> UsageSnapshot {
    UsageSnapshot(buckets: [LimitBucket(id: title, limitID: title, title: title,
        windowRole: "primary", usedPercent: used, resetsAt: nil, windowDurationMinutes: nil)],
        resetCredits: .empty, planType: nil, fetchedAt: .now)
}

@MainActor
private func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<1_000 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return false
}

@MainActor
@Test func foregroundSwitchUsesSeparateCachesAndPausesForOtherApps() async throws {
    let suite = "local.usageball.tests.providers.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let gpt = sampleUsage("GPT", used: 20)
    let ag = sampleUsage("AG", used: 70)
    defaults.set(try JSONEncoder().encode(gpt), forKey: "usageSnapshot.v1")
    defaults.set(try JSONEncoder().encode(ag), forKey: "usageSnapshot.antigravity.v1")
    let reads = PendingUsageReads()
    let store = UsageStore(defaults: defaults, snapshotReader: { try await reads.read($0) })
    defer { store.stop() }
    store.setForegroundApplication(bundleIdentifier: "com.openai.chat")
    #expect(store.snapshot?.tightestBucket?.remainingPercent == 80)
    #expect(await eventually { await reads.count(.chatGPT) == 1 })
    store.setForegroundApplication(bundleIdentifier: "com.google.antigravity")
    #expect(store.selectedProvider == .antigravity)
    #expect(store.snapshot?.tightestBucket?.remainingPercent == 30)
    #expect(await eventually { await reads.count(.antigravity) == 1 })
    store.setForegroundApplication(bundleIdentifier: "local.usageball.macos")
    #expect(store.isTrackingActive)
    store.setForegroundApplication(bundleIdentifier: "com.apple.finder")
    #expect(!store.isTrackingActive)
    #expect(store.selectedProvider == .antigravity)
    await store.refresh()
    #expect(await reads.count(.antigravity) == 1)
    await reads.finish(.chatGPT, .success(gpt))
    await reads.finish(.antigravity, .success(ag))
    let restored = UsageStore(defaults: defaults)
    #expect(restored.selectedProvider == .antigravity)
    #expect(restored.snapshot?.tightestBucket?.remainingPercent == 30)
}

@MainActor
@Test func staleGPTSuccessCannotOverwriteAntigravityOrItsLoadingState() async throws {
    let suite = "local.usageball.tests.race.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let reads = PendingUsageReads()
    let store = UsageStore(defaults: defaults, snapshotReader: { try await reads.read($0) })
    store.setForegroundApplication(bundleIdentifier: "com.openai.codex")
    #expect(await eventually { await reads.count(.chatGPT) == 1 })
    store.setForegroundApplication(bundleIdentifier: "com.google.antigravity")
    #expect(store.snapshot == nil)
    #expect(await eventually { await reads.count(.antigravity) == 1 })
    await reads.finish(.chatGPT, .success(sampleUsage("old GPT", used: 1)))
    for _ in 0..<20 { await Task.yield() }
    #expect(store.snapshot == nil)
    #expect(store.isRefreshing)
    await reads.finish(.antigravity, .success(sampleUsage("AG", used: 60)))
    #expect(await eventually { store.snapshot?.tightestBucket?.remainingPercent == 40 })
    #expect(store.connectionState == .ready)
    #expect(!store.isRefreshing)
    #expect(defaults.data(forKey: "usageSnapshot.v1") == nil)
    #expect(defaults.data(forKey: "usageSnapshot.antigravity.v1") != nil)
}

@MainActor
@Test func staleAntigravityErrorCannotBreakGPTAfterSwitching() async throws {
    let suite = "local.usageball.tests.error.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let reads = PendingUsageReads()
    let store = UsageStore(defaults: defaults, snapshotReader: { try await reads.read($0) })
    store.setForegroundApplication(bundleIdentifier: "com.google.antigravity")
    #expect(await eventually { await reads.count(.antigravity) == 1 })
    store.setForegroundApplication(bundleIdentifier: "com.openai.chat")
    #expect(await eventually { await reads.count(.chatGPT) == 1 })
    await reads.finish(.chatGPT, .success(sampleUsage("GPT", used: 10)))
    #expect(await eventually { store.connectionState == .ready })
    await reads.finish(.antigravity, .failure(AntigravityClientError.unavailable))
    for _ in 0..<20 { await Task.yield() }
    #expect(store.selectedProvider == .chatGPT)
    #expect(store.connectionState == .ready)
    #expect(store.snapshot?.tightestBucket?.remainingPercent == 90)
}

@MainActor
@Test func returningToSameProviderRejectsPrePauseResponse() async throws {
    let suite = "local.usageball.tests.resume.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let reads = PendingUsageReads()
    let store = UsageStore(defaults: defaults, snapshotReader: { try await reads.read($0) })
    store.setForegroundApplication(bundleIdentifier: "com.google.antigravity")
    #expect(await eventually { await reads.count(.antigravity) == 1 })
    store.setForegroundApplication(bundleIdentifier: "com.apple.finder")
    store.setForegroundApplication(bundleIdentifier: "com.google.antigravity")
    #expect(await eventually { await reads.count(.antigravity) == 2 })
    await reads.finish(.antigravity, .success(sampleUsage("stale", used: 1)))
    for _ in 0..<20 { await Task.yield() }
    #expect(store.snapshot == nil)
    #expect(store.isRefreshing)
    await reads.finish(.antigravity, .success(sampleUsage("fresh", used: 40)))
    #expect(await eventually { store.snapshot?.tightestBucket?.remainingPercent == 60 })
    #expect(!store.isRefreshing)
}
