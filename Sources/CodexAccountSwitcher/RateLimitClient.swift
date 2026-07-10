import Foundation

enum RateLimitError: LocalizedError {
    case unavailable
    case server(String)
    case timeout
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Bu hesab üçün limit məlumatı mövcud deyil."
        case .server(let message):
            return "Codex limit sorğusu uğursuz oldu: \(message)"
        case .timeout:
            return "Limit sorğusuna vaxtında cavab gəlmədi."
        case .malformedResponse:
            return "Codex limit cavabını oxumaq mümkün olmadı."
        }
    }
}

private struct RateLimitRPCResponse: Decodable {
    struct Result: Decodable {
        let rateLimits: Bucket?
    }

    struct Bucket: Decodable {
        let primary: RateLimitWindow?
        let secondary: RateLimitWindow?
        let planType: String?
    }

    struct RPCError: Decodable {
        let message: String
    }

    let id: Int?
    let result: Result?
    let error: RPCError?
}

struct RateLimitClient {
    func fetch(codexExecutable: URL, codexHome: URL) async throws -> AccountRateLimits {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = codexExecutable
        process.arguments = ["app-server", "--stdio"]
        var environment = ProcessInfo.processInfo.environment
        environment["CODEX_HOME"] = codexHome.path
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        try process.run()

        let initialize = #"{"method":"initialize","id":0,"params":{"clientInfo":{"name":"codex_account_switcher","title":"Codex Account Switcher","version":"1.2.0"}}}"# + "\n"
        try input.fileHandleForWriting.write(contentsOf: Data(initialize.utf8))

        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            if process.isRunning { process.terminate() }
        }

        return try await withThrowingTaskGroup(of: AccountRateLimits.self) { group in
            group.addTask {
                var buffer = Data()
                func readResponse(id: Int) throws -> RateLimitRPCResponse {
                    while true {
                        while let newline = buffer.firstIndex(of: 0x0A) {
                            let line = buffer[..<newline]
                            buffer.removeSubrange(...newline)
                            guard !line.isEmpty,
                                  let response = try? JSONDecoder().decode(RateLimitRPCResponse.self, from: Data(line)),
                                  response.id == id else {
                                continue
                            }
                            return response
                        }

                        let chunk = output.fileHandleForReading.availableData
                        guard !chunk.isEmpty else {
                            throw RateLimitError.malformedResponse
                        }
                        buffer.append(chunk)
                    }
                }

                let initializeResponse = try readResponse(id: 0)
                if let error = initializeResponse.error {
                    throw RateLimitError.server(error.message)
                }

                let rateLimitRequest = [
                    #"{"method":"initialized"}"#,
                    #"{"method":"account/rateLimits/read","id":1}"#
                ].joined(separator: "\n") + "\n"
                try input.fileHandleForWriting.write(contentsOf: Data(rateLimitRequest.utf8))

                while !Task.isCancelled {
                    let response = try readResponse(id: 1)
                    if let error = response.error {
                        throw RateLimitError.server(error.message)
                    }
                    guard let bucket = response.result?.rateLimits else {
                        throw RateLimitError.unavailable
                    }
                    return AccountRateLimits(
                        primary: bucket.primary,
                        secondary: bucket.secondary,
                        planType: bucket.planType,
                        fetchedAt: Date()
                    )
                }
                throw CancellationError()
            }

            group.addTask {
                try await Task.sleep(for: .seconds(15))
                if process.isRunning { process.terminate() }
                throw RateLimitError.timeout
            }

            guard let result = try await group.next() else {
                throw RateLimitError.unavailable
            }
            group.cancelAll()
            return result
        }
    }
}
