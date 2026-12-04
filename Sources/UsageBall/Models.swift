import Foundation

enum UsageProvider: String, Codable, CaseIterable, Sendable {
    case chatGPT
    case antigravity

    var displayName: String { self == .chatGPT ? "ChatGPT / Codex" : "Antigravity" }
    var badge: String { self == .chatGPT ? "GPT" : "AG" }

    static func foreground(bundleIdentifier: String?) -> UsageProvider? {
        if ChatGPTActivityPolicy.isChatGPT(bundleIdentifier: bundleIdentifier) { return .chatGPT }
        if bundleIdentifier == "com.google.antigravity" { return .antigravity }
        return nil
    }
}

enum UsageSeverity: String, Codable, Sendable, CaseIterable {
    case healthy
    case normal
    case warning
    case critical

    static func forRemainingPercent(_ value: Int) -> UsageSeverity {
        switch value {
        case 70...:
            .healthy
        case 40..<70:
            .normal
        case 20..<40:
            .warning
        default:
            .critical
        }
    }
}

struct SkinColor: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let value = UInt64(cleaned, radix: 16) ?? 0
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }
}

enum BallSkin: String, Codable, CaseIterable, Identifiable, Sendable {
    case green
    case blue
    case purple

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .green:
            "绿色"
        case .blue:
            "蓝色"
        case .purple:
            "紫色"
        }
    }

    var colors: [SkinColor] {
        switch self {
        case .green:
            [
                SkinColor(hex: "#C7F9CC"),
                SkinColor(hex: "#57CC99"),
                SkinColor(hex: "#22916C")
            ]
        case .blue:
            [
                SkinColor(hex: "#CDEEFF"),
                SkinColor(hex: "#62B6FF"),
                SkinColor(hex: "#2563D9")
            ]
        case .purple:
            [
                SkinColor(hex: "#C8B6E8"),
                SkinColor(hex: "#9B72CF"),
                SkinColor(hex: "#B76CCB")
            ]
        }
    }
}

struct LimitBucket: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let limitID: String
    let title: String
    let windowRole: String
    let usedPercent: Int
    let resetsAt: Date?
    let windowDurationMinutes: Int?

    var displayTitle: String {
        guard limitID == "antigravity" else { return title }
        // Localize at display time so existing offline caches also update.
        var seen = Set<String>()
        return title.components(separatedBy: " · ")
            .map { part in
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                switch trimmed.lowercased() {
                case "gemini models": return "Gemini 模型"
                case "claude and gpt models": return "Claude / GPT 模型"
                case "weekly limit remaining", "weekly": return "每周额度"
                case "five hour limit remaining", "5h": return "5 小时额度"
                default: return trimmed
                }
            }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .joined(separator: " · ")
    }

    var remainingPercent: Int {
        min(100, max(0, 100 - usedPercent))
    }

    var isVisible: Bool {
        guard limitID == "antigravity" else { return true }
        let combined = (title + " " + id).lowercased()
        let isExcludedThirdParty = ["claude", "gpt", "openai", "anthropic"].contains {
            combined.contains($0)
        }
        return !isExcludedThirdParty
    }

    var severity: UsageSeverity {
        UsageSeverity.forRemainingPercent(remainingPercent)
    }
}

struct ResetCredit: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String?
    let description: String?
    let grantedAt: Date
    let expiresAt: Date?
}

struct ResetCreditSummary: Codable, Equatable, Sendable {
    let availableCount: Int
    let credits: [ResetCredit]

    static let empty = ResetCreditSummary(availableCount: 0, credits: [])

    var nearestExpiration: Date? {
        credits.compactMap(\.expiresAt).min()
    }
}

struct UsageSnapshot: Codable, Equatable, Sendable {
    let buckets: [LimitBucket]
    let resetCredits: ResetCreditSummary
    let planType: String?
    let fetchedAt: Date

    var visibleBuckets: [LimitBucket] {
        let filtered = buckets.filter(\.isVisible)
        guard !filtered.isEmpty,
              filtered.allSatisfy({ $0.limitID == "antigravity" && $0.id.hasPrefix("antigravity:model:") })
        else {
            return filtered
        }

        // Collapse legacy cached per-model Antigravity lists into one concise Gemini summary.
        guard let tightest = filtered.min(by: { lhs, rhs in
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
            return filtered
        }

        let resetsAt = tightest.resetsAt ?? filtered.compactMap(\.resetsAt).min()
        let inferredFiveHour: Bool
        if let resetsAt {
            let interval = resetsAt.timeIntervalSince(fetchedAt)
            inferredFiveHour = interval >= 0 && interval <= 6 * 3_600
        } else {
            inferredFiveHour = false
        }

        return [
            LimitBucket(
                id: "antigravity:gemini:fallback",
                limitID: "antigravity",
                title: inferredFiveHour ? "Gemini 模型 · 5 小时额度" : "Gemini 模型 · 当前额度",
                windowRole: "primary",
                usedPercent: tightest.usedPercent,
                resetsAt: resetsAt,
                windowDurationMinutes: inferredFiveHour ? 300 : nil
            )
        ]
    }

    var tightestBucket: LimitBucket? {
        visibleBuckets.min {
            if $0.remainingPercent == $1.remainingPercent {
                return ($0.windowDurationMinutes ?? .max) < ($1.windowDurationMinutes ?? .max)
            }
            return $0.remainingPercent < $1.remainingPercent
        }
    }

    var fiveHourBucket: LimitBucket? {
        tightestBucket(durationMinutes: 300)
    }

    var sevenDayBucket: LimitBucket? {
        tightestBucket(durationMinutes: 10_080)
    }

    private func tightestBucket(durationMinutes: Int) -> LimitBucket? {
        visibleBuckets
            .filter { $0.windowDurationMinutes == durationMinutes }
            .min {
                if $0.remainingPercent == $1.remainingPercent {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return $0.remainingPercent < $1.remainingPercent
            }
    }
}

enum ResetOutcome: String, Codable, Sendable {
    case reset
    case nothingToReset
    case noCredit
    case alreadyRedeemed
}

enum ConnectionState: Equatable, Sendable {
    case starting
    case ready
    case unavailable(String)
}

enum ChatGPTActivityPolicy {
    static let supportedBundleIdentifiers: Set<String> = [
        "com.openai.codex",
        "com.openai.chat"
    ]

    static func isChatGPT(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else {
            return false
        }
        return supportedBundleIdentifiers.contains(bundleIdentifier)
    }
}

enum CountdownFormatter {
    static func string(until date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now)))
        if seconds == 0 {
            return "即将重置"
        }

        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60

        if days > 0 {
            return "\(days)天\(hours)小时后"
        }
        if hours > 0 {
            return "\(hours)小时\(minutes)分钟后"
        }
        return "\(max(1, minutes))分钟后"
    }
}

enum LimitTitleFormatter {
    static func title(limitID: String, limitName: String?, durationMinutes: Int?, role: String) -> String {
        let baseName: String
        if let limitName, !limitName.isEmpty {
            baseName = limitName
        } else if limitID.lowercased() == "codex" {
            baseName = "Codex"
        } else {
            baseName = limitID
        }

        let windowName: String
        switch durationMinutes {
        case 300:
            windowName = "5 小时窗口"
        case 1_440:
            windowName = "每日窗口"
        case 10_080:
            windowName = "7 天窗口"
        case .some(let minutes) where minutes >= 60 && minutes % 60 == 0:
            windowName = "\(minutes / 60) 小时窗口"
        case .some(let minutes):
            windowName = "\(minutes) 分钟窗口"
        case .none:
            windowName = role == "primary" ? "主窗口" : "次窗口"
        }

        return "\(baseName) · \(windowName)"
    }
}
