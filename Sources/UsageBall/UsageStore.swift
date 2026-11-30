import AppKit
import Foundation
import ServiceManagement

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var connectionState: ConnectionState = .starting
    @Published private(set) var isRefreshing = false
    @Published private(set) var isResetting = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var selectedProvider: UsageProvider = .chatGPT
    @Published private(set) var activeProvider: UsageProvider?

    var isChatGPTActive: Bool { activeProvider == .chatGPT }
    var isTrackingActive: Bool { activeProvider == selectedProvider }
    @Published private(set) var ballSkin: BallSkin

    private let defaults: UserDefaults
    private var cacheKey: String { Self.cacheKey(for: selectedProvider) }
    private var snapshots: [UsageProvider: UsageSnapshot] = [:]
    private var connectionStates: [UsageProvider: ConnectionState] = [:]
    private var activityGeneration = 0
    private let snapshotReader: (@Sendable (UsageProvider) async throws -> UsageSnapshot)?
    private let antigravityClient = AntigravityClient()
    private var client: CodexAppServerClient?
    private var refreshLoop: Task<Void, Never>?
    private var activeRead: Task<UsageSnapshot, any Error>?
    private var resetAttempt: (key: String, creditID: String?)?

    init(
        defaults: UserDefaults = .standard,
        snapshotReader: (@Sendable (UsageProvider) async throws -> UsageSnapshot)? = nil
    ) {
        self.defaults = defaults
        self.snapshotReader = snapshotReader
        ballSkin = BallSkin(rawValue: defaults.string(forKey: "ballSkin.v1") ?? "") ?? .blue
        selectedProvider = UsageProvider(rawValue: defaults.string(forKey: "selectedProvider.v1") ?? "") ?? .chatGPT
        for provider in UsageProvider.allCases {
            if let data = defaults.data(forKey: Self.cacheKey(for: provider)),
               let cached = try? JSONDecoder().decode(UsageSnapshot.self, from: data) {
                snapshots[provider] = cached
            }
        }
        snapshot = snapshots[selectedProvider]
        refreshLaunchAtLoginStatus()
    }

    private static func cacheKey(for provider: UsageProvider) -> String {
        // Retain the existing GPT cache when upgrading.
        provider == .chatGPT ? "usageSnapshot.v1" : "usageSnapshot.antigravity.v1"
    }

    var tightestBucket: LimitBucket? {
        snapshot?.tightestBucket
    }

    var hasCachedData: Bool {
        snapshot != nil
    }

    func start() {
        if refreshLoop != nil {
            return
        }

        if isTrackingActive {
            Task {
                await refresh()
            }
        }

        refreshLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                if Task.isCancelled {
                    break
                }
                await self?.refresh()
            }
        }
    }

    func stop() {
        activityGeneration += 1
        activeRead?.cancel()
        activeRead = nil
        isRefreshing = false
        refreshLoop?.cancel()
        refreshLoop = nil
        if let client {
            Task {
                await client.shutdown()
            }
        }
    }

    func refresh() async {
        guard isTrackingActive, !isRefreshing else { return }
        let provider = selectedProvider
        let generation = activityGeneration
        isRefreshing = true
        defer {
            if activityGeneration == generation {
                isRefreshing = false
                activeRead = nil
            }
        }
        do {
            let read = Task<UsageSnapshot, any Error> {
                try Task.checkCancellation()
                if let snapshotReader {
                    return try await snapshotReader(provider)
                } else if provider == .antigravity {
                    return try await antigravityClient.readSnapshot()
                } else {
                    guard let client = ensureClient() else { throw CodexClientError.executableMissing }
                    return try await client.readSnapshot()
                }
            }
            activeRead = read
            let fresh = try await read.value
            guard activityGeneration == generation, isTrackingActive else { return }
            snapshot = fresh
            snapshots[provider] = fresh
            connectionState = .ready
            connectionStates[provider] = .ready
            statusMessage = nil
            persist(fresh)
        } catch {
            guard activityGeneration == generation, isTrackingActive else { return }
            connectionState = .unavailable(Self.friendlyMessage(for: error, provider: provider))
            connectionStates[provider] = connectionState
            if provider == .chatGPT { client = nil }
        }
    }

    func consumeOneReset() async {
        guard isChatGPTActive, selectedProvider == .chatGPT else {
            statusMessage = "ChatGPT 在后台；切回 ChatGPT 后才能使用 reset。"
            return
        }
        guard !isResetting else {
            return
        }
        guard let client = ensureClient() else {
            statusMessage = "未找到 ChatGPT/Codex，无法使用 reset。"
            return
        }

        isResetting = true
        defer { isResetting = false }

        if resetAttempt == nil {
            resetAttempt = (
                key: UUID().uuidString,
                creditID: snapshot?.resetCredits.credits.first?.id
            )
        }
        guard let attempt = resetAttempt else {
            return
        }

        do {
            let outcome = try await client.consumeReset(
                creditID: attempt.creditID,
                idempotencyKey: attempt.key
            )

            resetAttempt = nil
            guard selectedProvider == .chatGPT else { return }
            switch outcome {
            case .reset:
                statusMessage = "用量已重置。"
            case .alreadyRedeemed:
                statusMessage = "这次 reset 已成功使用。"
            case .nothingToReset:
                statusMessage = "当前用量尚不需要重置。"
            case .noCredit:
                statusMessage = "没有可用的 reset。"
            }
            await refresh()
        } catch {
            guard selectedProvider == .chatGPT else { return }
            statusMessage = "重置失败：\(Self.friendlyMessage(for: error))。再次点击会安全重试同一次操作。"
            connectionState = .unavailable(Self.friendlyMessage(for: error))
            self.client = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            statusMessage = enabled ? "已设置登录时启动。" : "已关闭登录时启动。"
        } catch {
            refreshLaunchAtLoginStatus()
            statusMessage = "无法更改登录启动：\(error.localizedDescription)"
        }
    }

    func clearStatusMessage() {
        statusMessage = nil
    }

    func setBallSkin(_ skin: BallSkin) {
        ballSkin = skin
        defaults.set(skin.rawValue, forKey: "ballSkin.v1")
    }

    func setForegroundApplication(bundleIdentifier: String?) {
        // Clicking the nonactivating ball/details must not change its source.
        if bundleIdentifier == "local.usageball.macos" { return }
        setActiveProvider(UsageProvider.foreground(bundleIdentifier: bundleIdentifier))
    }

    func setChatGPTActive(_ active: Bool) {
        setActiveProvider(active ? .chatGPT : nil)
    }

    private func setActiveProvider(_ provider: UsageProvider?) {
        guard activeProvider != provider else { return }
        let previous = activeProvider
        activityGeneration += 1
        activeRead?.cancel()
        activeRead = nil
        activeProvider = provider
        isRefreshing = false
        statusMessage = nil
        if let provider {
            selectedProvider = provider
            defaults.set(provider.rawValue, forKey: "selectedProvider.v1")
            snapshot = snapshots[provider]
            connectionState = connectionStates[provider] ?? .starting
            Task { await refresh() }
        }
        if previous == .chatGPT && provider != .chatGPT {
            let oldClient = client
            client = nil
            Task { await oldClient?.shutdown() }
        }
    }

    private func ensureClient() -> CodexAppServerClient? {
        if let client {
            return client
        }
        guard let executable = CodexExecutableLocator.locate() else {
            return nil
        }
        let newClient = CodexAppServerClient(executableURL: executable)
        client = newClient
        return newClient
    }

    private func persist(_ snapshot: UsageSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: cacheKey)
        }
    }

    private func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
    }

    private static func friendlyMessage(for error: any Error, provider: UsageProvider = .chatGPT) -> String {
        if provider == .antigravity {
            return (error as? AntigravityClientError)?.errorDescription
                ?? "读取 Antigravity 额度失败，请检查 Antigravity 登录状态及网络后重试。"
        }
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            if description.localizedCaseInsensitiveContains("401")
                || description.localizedCaseInsensitiveContains("unauthorized")
            {
                return "登录已失效，请在 ChatGPT 或 Codex CLI 中重新登录"
            }
            return description
        }
        return error.localizedDescription
    }
}
