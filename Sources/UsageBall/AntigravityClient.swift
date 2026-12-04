import Foundation
import CoreFoundation
import Darwin

enum AntigravityClientError: LocalizedError, Sendable {
    case notRunning
    case unauthenticated
    case unavailable
    case noQuota

    var errorDescription: String? {
        switch self {
        case .notRunning: "请打开 Antigravity 并完成登录，等待本机服务启动后重试。"
        case .unauthenticated: "Antigravity 本机连接已失效，请重新打开 Antigravity 后重试。"
        case .unavailable: "暂时无法连接 Antigravity 本机服务，请稍后重试。"
        case .noQuota: "Antigravity 尚未返回可显示的额度，请确认已登录并打开过设置中的 Models 页面。"
        }
    }
}

// These are local connection credentials, never Google OAuth tokens. They are
// loaded on each refresh, used only on loopback, and never logged or cached.
struct AntigravityConnection: Decodable, Sendable {
    let pid: Int32
    let httpPort: Int
    let csrfToken: String

    var isValid: Bool {
        pid > 0 && (1024...65535).contains(httpPort)
            && !csrfToken.isEmpty && !csrfToken.contains("\r") && !csrfToken.contains("\n")
    }

    static func discover(directory: URL) -> [AntigravityConnection] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("hub_") && $0.pathExtension == "json" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }
            .prefix(8)
            .compactMap { url in
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size <= 16_384,
                      let data = try? Data(contentsOf: url),
                      let connection = try? JSONDecoder().decode(Self.self, from: data),
                      connection.isValid
                else { return nil }
                // A stale daemon file must not send its credential to a recycled port.
                guard kill(connection.pid, 0) == 0 || errno == EPERM else { return nil }
                return connection
            }
    }
}

private final class LocalOnlySessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // Never forward the local CSRF credential to a redirect target.
        completionHandler(nil)
    }
}

actor AntigravityClient {
    private let directory: URL
    private let session: URLSession

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".gemini/antigravity/daemon")) {
        self.directory = directory
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        session = URLSession(configuration: configuration, delegate: LocalOnlySessionDelegate(), delegateQueue: nil)
    }

    func readSnapshot() async throws -> UsageSnapshot {
        let connections = AntigravityConnection.discover(directory: directory)
        guard !connections.isEmpty else { throw AntigravityClientError.notRunning }
        var lastError: any Error = AntigravityClientError.unavailable
        for connection in connections {
            try Task.checkCancellation()
            // Recent releases expose shared quota groups (5h + weekly). Try forceRefresh
            // first, then fall back to cached summary before downgrading to per-model quotaInfo.
            let attempts: [(method: String, body: String)] = [
                ("RetrieveUserQuotaSummary", "{\"forceRefresh\":true}"),
                ("RetrieveUserQuotaSummary", "{\"forceRefresh\":false}"),
                ("GetUserStatus", "{}"),
                ("GetCommandModelConfigs", "{}")
            ]
            for attempt in attempts {
                try Task.checkCancellation()
                do {
                    let data = try await request(attempt.method, body: attempt.body, connection: connection)
                    return try AntigravityQuotaParser.parse(data)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    lastError = error
                    if case AntigravityClientError.unauthenticated = error { break }
                }
            }
        }
        throw lastError
    }

    private func request(_ method: String, body: String, connection: AntigravityConnection) async throws -> Data {
        let url = URL(string: "http://127.0.0.1:\(connection.httpPort)/exa.language_server_pb.LanguageServerService/\(method)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue(connection.csrfToken, forHTTPHeaderField: "x-codeium-csrf-token")
        request.httpBody = Data(body.utf8)
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw AntigravityClientError.unavailable }
        if response.statusCode == 401 || response.statusCode == 403 { throw AntigravityClientError.unauthenticated }
        guard response.statusCode == 200, data.count <= 4_194_304 else { throw AntigravityClientError.unavailable }
        return data
    }
}

enum AntigravityQuotaParser {
    static func parse(_ data: Data, now: Date = .now) throws -> UsageSnapshot {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AntigravityClientError.noQuota
        }
        var buckets: [LimitBucket] = []
        var ids = Set<String>()
        let response = object(root, "response") ?? root
        let groups = array(response, "groups")
        let hasNamedGeminiGroup = groups.contains { isGeminiLabel(string($0, "displayName") ?? "") }
        for (index, group) in groups.enumerated() {
            let groupName = string(group, "displayName") ?? ""
            if hasNamedGeminiGroup {
                guard isGeminiLabel(groupName) else { continue }
            } else {
                guard !isExcludedThirdPartyLabel(groupName) else { continue }
            }
            for item in array(group, "buckets") {
                if let bucket = summaryBucket(item, groupName: groupName, groupID: "group-\(index)") {
                    if ids.insert(bucket.id).inserted { buckets.append(bucket) }
                }
            }
        }
        // The top-level buckets field is deprecated when groups are supplied.
        if groups.isEmpty {
            for item in array(response, "buckets") {
                if let bucket = summaryBucket(item, groupName: "", groupID: "summary"),
                   isGeminiLabel(bucket.title) || isGeminiLabel(bucket.id),
                   ids.insert(bucket.id).inserted { buckets.append(bucket) }
            }
        }

        let user = object(root, "userStatus") ?? root
        if buckets.isEmpty {
            let config = object(user, "cascadeModelConfigData") ?? root
            var modelBuckets: [LimitBucket] = []
            for item in array(config, "clientModelConfigs") {
                guard let quota = object(item, "quotaInfo"), item["disabled"] as? Bool != true else { continue }
                let modelID = string(item, "modelId") ?? ""
                let name = string(item, "label") ?? (modelID.isEmpty ? "模型额度" : modelID)
                guard isGeminiLabel(name) || isGeminiLabel(modelID) else { continue }
                // Proto3 omits a zero-valued remainingFraction for exhausted models.
                guard let fraction = fraction(quota, defaultZero: true) else { continue }
                let id = "model:" + (modelID.isEmpty ? name : modelID)
                if ids.insert(id).inserted {
                    modelBuckets.append(makeBucket(id: id, title: name, fraction: fraction,
                                                   reset: date(value(quota, "resetTime")), duration: nil))
                }
            }
            if let aggregated = aggregateModelBuckets(modelBuckets, now: now) {
                buckets.append(aggregated)
            }
        }
        guard !buckets.isEmpty else { throw AntigravityClientError.noQuota }
        let planStatus = object(user, "planStatus") ?? [:]
        let plan = object(planStatus, "planInfo") ?? object(user, "planInfo") ?? object(root, "planInfo") ?? [:]
        let tier = object(user, "userTier") ?? [:]
        let planName = string(tier, "name") ?? string(plan, "planName") ?? string(user, "g1Tier")
        return UsageSnapshot(buckets: buckets, resetCredits: .empty, planType: planName, fetchedAt: now)
    }

    private static func summaryBucket(_ item: [String: Any], groupName: String, groupID: String) -> LimitBucket? {
        guard item["disabled"] as? Bool != true, let remaining = fraction(item, defaultZero: false) else { return nil }
        let bucketID = string(item, "bucketId") ?? ""
        let name = string(item, "displayName") ?? (bucketID.isEmpty ? "可用额度" : bucketID)
        let window = string(item, "window") ?? ""
        let title = [groupName, name, window].filter { !$0.isEmpty }.joined(separator: " · ")
        let id = groupID + ":" + (bucketID.isEmpty ? name + ":" + window : bucketID)
        let duration = windowMinutes(window) ?? windowMinutes(name) ?? windowMinutes(bucketID)
        return makeBucket(id: id, title: title, fraction: remaining,
                          reset: date(value(item, "resetTime")), duration: duration)
    }

    private static func aggregateModelBuckets(_ buckets: [LimitBucket], now: Date) -> LimitBucket? {
        guard let tightest = buckets.min(by: { lhs, rhs in
            if lhs.remainingPercent != rhs.remainingPercent {
                return lhs.remainingPercent < rhs.remainingPercent
            }
            let lhsReset = lhs.resetsAt ?? .distantFuture
            let rhsReset = rhs.resetsAt ?? .distantFuture
            if lhsReset != rhsReset {
                return lhsReset < rhsReset
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }) else {
            return nil
        }

        let resetsAt = tightest.resetsAt ?? buckets.compactMap(\.resetsAt).min()
        let inferredFiveHour: Bool
        if let resetsAt {
            let interval = resetsAt.timeIntervalSince(now)
            inferredFiveHour = interval >= 0 && interval <= 6 * 3_600
        } else {
            inferredFiveHour = false
        }

        return LimitBucket(
            id: "antigravity:gemini:fallback",
            limitID: "antigravity",
            title: inferredFiveHour ? "Gemini 模型 · 5 小时额度" : "Gemini 模型 · 当前额度",
            windowRole: "primary",
            usedPercent: tightest.usedPercent,
            resetsAt: resetsAt,
            windowDurationMinutes: inferredFiveHour ? 300 : nil
        )
    }

    private static func makeBucket(id: String, title: String, fraction: Double, reset: Date?, duration: Int?) -> LimitBucket {
        let percent = Int((min(1, max(0, fraction)) * 100).rounded())
        return LimitBucket(id: "antigravity:" + id, limitID: "antigravity", title: title,
                           windowRole: "primary", usedPercent: 100 - percent, resetsAt: reset,
                           windowDurationMinutes: duration)
    }

    private static func fraction(_ object: [String: Any], defaultZero: Bool) -> Double? {
        if let number = value(object, "remainingFraction") as? NSNumber,
           CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite { return number.doubleValue }
        if let text = value(object, "remainingFraction") as? String,
           let number = Double(text), number.isFinite { return number }
        if defaultZero && value(object, "remainingFraction") == nil { return 0 }
        return nil
    }

    static func date(_ value: Any?) -> Date? {
        if let text = value as? String {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        }
        if let object = value as? [String: Any] {
            let seconds = (object["seconds"] as? NSNumber)?.doubleValue
                ?? (object["seconds"] as? String).flatMap(Double.init)
            if let seconds, seconds.isFinite {
                return Date(timeIntervalSince1970: seconds + ((object["nanos"] as? NSNumber)?.doubleValue ?? 0) / 1_000_000_000)
            }
        }
        return nil
    }

    static func windowMinutes(_ text: String) -> Int? {
        let text = text.lowercased().replacingOccurrences(of: " ", with: "")
        if ["5h", "5hours", "5-hour", "five_hour", "5小时"].contains(where: text.contains) { return 300 }
        if ["7d", "7days", "7-day", "week", "7天"].contains(where: text.contains) { return 10_080 }
        if ["24h", "1day", "daily", "每日"].contains(where: text.contains) { return 1_440 }
        return nil
    }

    private static func isGeminiLabel(_ text: String) -> Bool {
        text.localizedCaseInsensitiveContains("gemini")
    }

    private static func isExcludedThirdPartyLabel(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        return ["claude", "gpt", "openai", "anthropic"].contains { lowercased.contains($0) }
    }

    private static func value(_ object: [String: Any], _ key: String) -> Any? {
        let snake = key.reduce(into: "") { result, character in
            if character.isUppercase { result += "_" + character.lowercased() } else { result.append(character) }
        }
        return object[key] ?? object[snake]
    }
    private static func object(_ object: [String: Any], _ key: String) -> [String: Any]? { value(object, key) as? [String: Any] }
    private static func array(_ object: [String: Any], _ key: String) -> [[String: Any]] { value(object, key) as? [[String: Any]] ?? [] }
    private static func string(_ object: [String: Any], _ key: String) -> String? {
        guard let text = value(object, key) as? String, !text.isEmpty else { return nil }
        return text
    }
}
