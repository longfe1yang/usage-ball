import AppKit
import Foundation

@MainActor
enum CodexExecutableLocator {
    static let supportedBundleIdentifiers = [
        "com.openai.codex",
        "com.openai.chat"
    ]

    static let bundledRelativePaths = [
        "Contents/Resources/codex-cli/bin/codex",
        "Contents/Resources/codex"
    ]

    static func locate() -> URL? {
        let fileManager = FileManager.default

        var discoveredApplications: [URL] = []
        for bundleIdentifier in supportedBundleIdentifiers {
            guard
                let appURL = NSWorkspace.shared.urlForApplication(
                    withBundleIdentifier: bundleIdentifier
                ),
                !discoveredApplications.contains(appURL)
            else {
                continue
            }
            discoveredApplications.append(appURL)
        }

        for appURL in discoveredApplications {
            for bundled in bundledCandidateURLs(for: appURL)
            where fileManager.isExecutableFile(atPath: bundled.path) {
                return bundled
            }
        }

        let fixedCandidates = [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            "\(NSHomeDirectory())/.local/bin/codex"
        ]
        for path in fixedCandidates where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        if let pathValue = ProcessInfo.processInfo.environment["PATH"] {
            for directory in pathValue.split(separator: ":") {
                let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent("codex")
                if fileManager.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        return nil
    }

    static func bundledCandidateURLs(for appURL: URL) -> [URL] {
        bundledRelativePaths.map { appURL.appendingPathComponent($0) }
    }
}

enum CodexClientError: LocalizedError, Sendable {
    case executableMissing
    case launchFailed(String)
    case connectionClosed(String)
    case timeout
    case malformedResponse
    case rpc(code: Int?, message: String)

    var errorDescription: String? {
        switch self {
        case .executableMissing:
            "未找到 ChatGPT 或 Codex CLI"
        case .launchFailed(let message):
            "无法启动 Codex 服务：\(message)"
        case .connectionClosed(let message):
            message.isEmpty ? "Codex 服务已断开" : "Codex 服务已断开：\(message)"
        case .timeout:
            "读取用量超时，请检查网络后重试"
        case .malformedResponse:
            "Codex 返回了无法识别的数据"
        case .rpc(_, let message):
            message
        }
    }
}

private enum JSONValue: Codable, Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }
}

private struct RPCErrorPayload: Decodable, Sendable {
    let code: Int?
    let message: String
}

private struct RPCEnvelope<Result: Decodable & Sendable>: Decodable, Sendable {
    let result: Result?
    let error: RPCErrorPayload?
}

private struct InitializeResult: Decodable, Sendable {
    let userAgent: String?
}

struct RawRateLimitWindow: Codable, Sendable {
    let usedPercent: Int
    let windowDurationMins: Int?
    let resetsAt: Int64?
}

struct RawRateLimitSnapshot: Codable, Sendable {
    let limitId: String?
    let limitName: String?
    let primary: RawRateLimitWindow?
    let secondary: RawRateLimitWindow?
    let planType: String?
}

struct RawResetCredit: Codable, Sendable {
    let id: String
    let status: String
    let grantedAt: Int64
    let expiresAt: Int64?
    let title: String?
    let description: String?
}

struct RawResetCreditSummary: Codable, Sendable {
    let availableCount: Int
    let credits: [RawResetCredit]?
}

struct RawRateLimitsResponse: Codable, Sendable {
    let rateLimits: RawRateLimitSnapshot
    let rateLimitsByLimitId: [String: RawRateLimitSnapshot]?
    let rateLimitResetCredits: RawResetCreditSummary?
}

private struct RawResetResponse: Decodable, Sendable {
    let outcome: ResetOutcome
}

actor CodexAppServerClient {
    private let executableURL: URL
    private var process: Process?
    private var inputHandle: FileHandle?
    private var outputHandle: FileHandle?
    private var errorHandle: FileHandle?
    private var readBuffer = Data()
    private var stderrText = ""
    private var nextRequestID = 1
    private var pending: [Int: CheckedContinuation<Data, any Error>] = [:]
    private var initialized = false

    init(executableURL: URL) {
        self.executableURL = executableURL
    }

    func readSnapshot() async throws -> UsageSnapshot {
        let response: RawRateLimitsResponse = try await request(
            method: "account/rateLimits/read",
            params: .null
        )
        return Self.mapSnapshot(response, fetchedAt: Date())
    }

    func consumeReset(creditID: String?, idempotencyKey: String) async throws -> ResetOutcome {
        var params: [String: JSONValue] = [
            "idempotencyKey": .string(idempotencyKey)
        ]
        params["creditId"] = creditID.map(JSONValue.string) ?? .null

        let response: RawResetResponse = try await request(
            method: "account/rateLimitResetCredit/consume",
            params: .object(params)
        )
        return response.outcome
    }

    func shutdown() {
        closeConnection(reason: CodexClientError.connectionClosed(""))
    }

    nonisolated static func decodeSnapshotEnvelope(_ data: Data, fetchedAt: Date) throws -> UsageSnapshot {
        let response: RawRateLimitsResponse = try decodeEnvelope(data)
        return mapSnapshot(response, fetchedAt: fetchedAt)
    }

    nonisolated static func decodeResetEnvelope(_ data: Data) throws -> ResetOutcome {
        let response: RawResetResponse = try decodeEnvelope(data)
        return response.outcome
    }

    private func request<Response: Decodable & Sendable>(
        method: String,
        params: JSONValue
    ) async throws -> Response {
        do {
            try await ensureStarted()
            let data = try await sendRequest(method: method, params: params)
            return try Self.decodeEnvelope(data)
        } catch {
            if initialized {
                closeConnection(reason: error)
            }
            throw error
        }
    }

    private func ensureStarted() async throws {
        if process?.isRunning == true, initialized {
            return
        }

        closeConnection(reason: CodexClientError.connectionClosed(""))

        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()

        process.executableURL = executableURL
        process.arguments = ["app-server", "--stdio"]
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let output = outputPipe.fileHandleForReading
        let errorOutput = errorPipe.fileHandleForReading

        output.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task {
                await self?.receiveOutput(data)
            }
        }
        errorOutput.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task {
                await self?.receiveErrorOutput(data)
            }
        }
        process.terminationHandler = { [weak self] terminatedProcess in
            let status = terminatedProcess.terminationStatus
            Task {
                await self?.processTerminated(status: status)
            }
        }

        self.process = process
        inputHandle = inputPipe.fileHandleForWriting
        outputHandle = output
        errorHandle = errorOutput
        readBuffer.removeAll(keepingCapacity: true)
        stderrText = ""
        initialized = false

        do {
            try process.run()
        } catch {
            closeConnection(reason: CodexClientError.launchFailed(error.localizedDescription))
            throw CodexClientError.launchFailed(error.localizedDescription)
        }

        let initializeParams: JSONValue = .object([
            "clientInfo": .object([
                "name": .string("usage-ball"),
                "title": .string("用量提示球"),
                "version": .string("1.2.3")
            ]),
            "capabilities": .object([
                "experimentalApi": .bool(true)
            ])
        ])

        let initializeData = try await sendRequest(method: "initialize", params: initializeParams)
        let _: InitializeResult = try Self.decodeEnvelope(initializeData)
        try sendNotification(method: "initialized")
        initialized = true
    }

    private func sendRequest(method: String, params: JSONValue) async throws -> Data {
        guard let inputHandle else {
            throw CodexClientError.connectionClosed(stderrText)
        }

        let requestID = nextRequestID
        nextRequestID += 1
        let request: JSONValue = .object([
            "id": .number(Double(requestID)),
            "method": .string(method),
            "params": params
        ])

        var encoded = try JSONEncoder().encode(request)
        encoded.append(0x0A)

        return try await withCheckedThrowingContinuation { continuation in
            pending[requestID] = continuation
            do {
                try inputHandle.write(contentsOf: encoded)
            } catch {
                pending.removeValue(forKey: requestID)
                continuation.resume(throwing: error)
                return
            }

            Task {
                try? await Task.sleep(for: .seconds(20))
                self.timeoutRequest(requestID)
            }
        }
    }

    private func sendNotification(method: String) throws {
        guard let inputHandle else {
            throw CodexClientError.connectionClosed(stderrText)
        }
        let notification: JSONValue = .object([
            "method": .string(method)
        ])
        var encoded = try JSONEncoder().encode(notification)
        encoded.append(0x0A)
        try inputHandle.write(contentsOf: encoded)
    }

    private func timeoutRequest(_ requestID: Int) {
        guard let continuation = pending.removeValue(forKey: requestID) else {
            return
        }
        continuation.resume(throwing: CodexClientError.timeout)
    }

    private func receiveOutput(_ data: Data) {
        if data.isEmpty {
            return
        }
        readBuffer.append(data)

        while let newlineIndex = readBuffer.firstIndex(of: 0x0A) {
            let line = Data(readBuffer[..<newlineIndex])
            readBuffer.removeSubrange(...newlineIndex)
            handleLine(line)
        }
    }

    private func handleLine(_ line: Data) {
        guard
            !line.isEmpty,
            let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
            let requestID = Self.integerID(object["id"]),
            let continuation = pending.removeValue(forKey: requestID)
        else {
            return
        }
        continuation.resume(returning: line)
    }

    private func receiveErrorOutput(_ data: Data) {
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
            return
        }
        stderrText.append(text)
        if stderrText.count > 2_000 {
            stderrText = String(stderrText.suffix(2_000))
        }
    }

    private func processTerminated(status: Int32) {
        let detail = stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
        closeConnection(
            reason: CodexClientError.connectionClosed(
                detail.isEmpty ? "退出状态 \(status)" : detail
            )
        )
    }

    private func closeConnection(reason: any Error) {
        outputHandle?.readabilityHandler = nil
        errorHandle?.readabilityHandler = nil

        if let process, process.isRunning {
            process.terminate()
        }

        process = nil
        inputHandle = nil
        outputHandle = nil
        errorHandle = nil
        initialized = false
        readBuffer.removeAll(keepingCapacity: false)

        let continuations = pending.values
        pending.removeAll()
        for continuation in continuations {
            continuation.resume(throwing: reason)
        }
    }

    private nonisolated static func decodeEnvelope<Response: Decodable & Sendable>(
        _ data: Data
    ) throws -> Response {
        let envelope = try JSONDecoder().decode(RPCEnvelope<Response>.self, from: data)
        if let error = envelope.error {
            throw CodexClientError.rpc(code: error.code, message: error.message)
        }
        guard let result = envelope.result else {
            throw CodexClientError.malformedResponse
        }
        return result
    }

    private nonisolated static func integerID(_ value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }
        if let value = value as? NSNumber {
            return value.intValue
        }
        return nil
    }

    private nonisolated static func mapSnapshot(
        _ response: RawRateLimitsResponse,
        fetchedAt: Date
    ) -> UsageSnapshot {
        var snapshots: [(String, RawRateLimitSnapshot)] = []
        if let byID = response.rateLimitsByLimitId, !byID.isEmpty {
            snapshots = byID.sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
        } else {
            snapshots = [(response.rateLimits.limitId ?? "codex", response.rateLimits)]
        }

        var buckets: [LimitBucket] = []
        var planType: String?
        for (dictionaryID, snapshot) in snapshots {
            let limitID = snapshot.limitId ?? dictionaryID
            planType = planType ?? snapshot.planType

            let windows: [(String, RawRateLimitWindow?)] = [
                ("primary", snapshot.primary),
                ("secondary", snapshot.secondary)
            ]
            for (role, optionalWindow) in windows {
                guard let window = optionalWindow else {
                    continue
                }
                let bucket = LimitBucket(
                    id: "\(limitID)-\(role)",
                    limitID: limitID,
                    title: LimitTitleFormatter.title(
                        limitID: limitID,
                        limitName: snapshot.limitName,
                        durationMinutes: window.windowDurationMins,
                        role: role
                    ),
                    windowRole: role,
                    usedPercent: min(100, max(0, window.usedPercent)),
                    resetsAt: window.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                    windowDurationMinutes: window.windowDurationMins
                )
                buckets.append(bucket)
            }
        }

        buckets.sort {
            let leftDuration = $0.windowDurationMinutes ?? .max
            let rightDuration = $1.windowDurationMinutes ?? .max
            if leftDuration == rightDuration {
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            return leftDuration < rightDuration
        }

        let rawSummary = response.rateLimitResetCredits
        let credits = rawSummary?.credits?
            .filter { $0.status == "available" }
            .map {
                ResetCredit(
                    id: $0.id,
                    title: $0.title,
                    description: $0.description,
                    grantedAt: Date(timeIntervalSince1970: TimeInterval($0.grantedAt)),
                    expiresAt: $0.expiresAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                )
            } ?? []

        return UsageSnapshot(
            buckets: buckets,
            resetCredits: ResetCreditSummary(
                availableCount: max(0, rawSummary?.availableCount ?? 0),
                credits: credits
            ),
            planType: planType,
            fetchedAt: fetchedAt
        )
    }
}
