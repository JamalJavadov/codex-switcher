import Darwin
import Foundation

enum RateLimitError: LocalizedError, Equatable {
    case unavailable
    case server(String)
    case timeout
    case malformedResponse
    case wrongAccount

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Bu hesab üçün limit məlumatı mövcud deyil."
        case .server(let message):
            return AuthenticationMessage.requiresLogin(message)
                ? AuthenticationMessage.loginRequired
                : "Limitlər oxunmadı. Bir az sonra yenidən yoxlayın."
        case .timeout:
            return "Limit sorğusuna vaxtında cavab gəlmədi."
        case .wrongAccount:
            return "Limit cavabı seçilmiş workspace-ə aid deyil."
        case .malformedResponse:
            return "Codex limit cavabını oxumaq mümkün olmadı."
        }
    }
}

private struct RateLimitResponse: Decodable {
    struct Bucket: Decodable {
        let primary: RateLimitWindow?
        let secondary: RateLimitWindow?
        let planType: String?

        private enum CodingKeys: String, CodingKey { case primary, secondary, planType }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            primary = try? container.decode(RateLimitWindow.self, forKey: .primary)
            secondary = try? container.decode(RateLimitWindow.self, forKey: .secondary)
            planType = try? container.decode(String.self, forKey: .planType)
        }
    }

    let rateLimits: Bucket
    let rateLimitsByLimitId: [String: Bucket]?
    let accountId: String?
    let ordinaryUsageAllowed: Bool?
    let rateLimitResetCredits: ResetCredits?

    struct ResetCredits: Decodable {
        let availableCount: Int?
    }

    private enum CodingKeys: String, CodingKey {
        case rateLimits, rateLimitsByLimitId, accountId, ordinaryUsageAllowed, rateLimitResetCredits
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rateLimits = try container.decode(Bucket.self, forKey: .rateLimits)
        rateLimitsByLimitId = try? container.decodeIfPresent([String: Bucket].self, forKey: .rateLimitsByLimitId)
        accountId = try? container.decodeIfPresent(String.self, forKey: .accountId)
        ordinaryUsageAllowed = try? container.decodeIfPresent(Bool.self, forKey: .ordinaryUsageAllowed)
        rateLimitResetCredits = try? container.decodeIfPresent(ResetCredits.self, forKey: .rateLimitResetCredits)
    }
}

enum ResetCreditOutcome: String, Equatable, Sendable {
    case reset
    case nothingToReset
    case noCredit
    case alreadyRedeemed
}

struct RateLimitClient {
    var timeout: Duration = .seconds(15)

    func fetch(codexExecutable: URL, codexHome: URL, expectedWorkspace: String? = nil) async throws -> AccountRateLimits {
        let result = try await withSession(codexExecutable: codexExecutable, codexHome: codexHome) { request in
            try await request(#"{"method":"account/rateLimits/read","id":1}"#, 1)
        }
        return try Self.parse(result, expectedWorkspace: expectedWorkspace)
    }

    /// Redeems one earned reset credit for the account in `codexHome`. Retries must reuse `idempotencyKey`.
    func consumeResetCredit(
        codexExecutable: URL, codexHome: URL, idempotencyKey: UUID
    ) async throws -> ResetCreditOutcome {
        let result = try await withSession(codexExecutable: codexExecutable, codexHome: codexHome) { request in
            try await request(
                #"{"method":"account/rateLimitResetCredit/consume","id":1,"params":{"idempotencyKey":"\#(idempotencyKey.uuidString)"}}"#,
                1
            )
        }
        guard let object = (try? JSONSerialization.jsonObject(with: result)) as? [String: Any],
              let raw = object["outcome"] as? String,
              let outcome = ResetCreditOutcome(rawValue: raw) else {
            throw RateLimitError.malformedResponse
        }
        return outcome
    }

    private func withSession(
        codexExecutable: URL,
        codexHome: URL,
        operation: (_ request: (String, Int) async throws -> Data) async throws -> Data
    ) async throws -> Data {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = codexExecutable
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.environment = CodexProcess.environment(home: codexHome)
        process.currentDirectoryURL = codexHome
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            CodexProcess.stop(process)
        }

        try Task.checkCancellation()
        try process.run()
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw RateLimitError.malformedResponse
        }
        let descriptor = output.fileHandleForReading.fileDescriptor
        guard fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else { throw RateLimitError.malformedResponse }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        var buffer = Data()

        func send(_ message: String) throws {
            try input.fileHandleForWriting.write(contentsOf: Data((message + "\n").utf8))
        }

        func response(id: Int) async throws -> Data {
            var bytes = [UInt8](repeating: 0, count: 16_384)
            while ContinuousClock.now < deadline {
                try Task.checkCancellation()
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = Data(buffer[..<newline])
                    buffer.removeSubrange(...newline)
                    guard let envelope = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                          envelope["id"] as? Int == id else { continue }
                    if let error = envelope["error"] as? [String: Any] {
                        throw RateLimitError.server(error["message"] as? String ?? "")
                    }
                    guard let result = envelope["result"] as? [String: Any] else {
                        throw RateLimitError.malformedResponse
                    }
                    return try JSONSerialization.data(withJSONObject: result)
                }

                let count = bytes.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if count > 0 {
                    buffer.append(contentsOf: bytes.prefix(count))
                    guard buffer.count <= 2_000_000 else { throw RateLimitError.malformedResponse }
                } else if count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) {
                    throw RateLimitError.malformedResponse
                } else {
                    try await Task.sleep(for: .milliseconds(20))
                }
            }
            throw RateLimitError.timeout
        }

        try send(#"{"method":"initialize","id":0,"params":{"clientInfo":{"name":"codex_account_switcher","title":"Codex Account Switcher","version":"1.9.0"}}}"#)
        _ = try await response(id: 0)
        try send(#"{"method":"initialized"}"#)
        return try await operation { message, id in
            try send(message)
            return try await response(id: id)
        }
    }

    static func parse(_ result: Data, expectedWorkspace: String?) throws -> AccountRateLimits {
        guard let parsed = try? JSONDecoder().decode(RateLimitResponse.self, from: result) else {
            throw RateLimitError.malformedResponse
        }
        if let expectedWorkspace, let actual = parsed.accountId, !actual.isEmpty, actual != expectedWorkspace {
            throw RateLimitError.wrongAccount
        }
        let bucket = if parsed.rateLimits.primary == nil, parsed.rateLimits.secondary == nil,
                        let codexBucket = parsed.rateLimitsByLimitId?["codex"] { codexBucket }
                     else { parsed.rateLimits }
        return AccountRateLimits(
            primary: bucket.primary, secondary: bucket.secondary,
            planType: bucket.planType ?? parsed.rateLimits.planType, fetchedAt: Date(),
            ordinaryUsageAllowed: parsed.ordinaryUsageAllowed,
            resetCreditsAvailable: parsed.rateLimitResetCredits?.availableCount
        )
    }
}
