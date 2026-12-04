import Foundation

enum CodexUsageError: LocalizedError {
    case processFailed(Int32)
    case timeout
    case fiveHourWindowUnavailable
    case tooCloseToLimit(Double)
    case windowChanged
    case otherLimitExhausted
    case noResponse
    case authenticationFailed
    case limitExceeded

    var errorDescription: String? {
        switch self {
        case .processFailed(let status):
            return "Codex ölçülü istifadə sorğusunu tamamlamadı (çıxış kodu: \(status))."
        case .timeout:
            return "Codex ölçülü istifadə sorğusuna ayrılmış vaxt ərzində cavab vermədi."
        case .fiveHourWindowUnavailable:
            return "Bu hesab üçün 5 saatlıq limit göstəricisi tapılmadı."
        case .windowChanged:
            return "Limit pəncərəsi dəyişdi və ya göstərici gerilədi. Artıq istifadə yaratmamaq üçün dayandırıldı. Limitləri yeniləyin."
        case .otherLimitExhausted:
            return "Həftəlik və ya digər limit doludur. Yenilənənədək bu hesabda əlavə istifadə yaradılmadı."
        case .noResponse:
            return "Codex tamamlanmış mətn cavabı qaytarmadı. Əlavə sorğu göndərilmədi."
        case .authenticationFailed:
            return AuthenticationMessage.loginRequired
        case .limitExceeded:
            return "Codex istifadə limitinin dolduğunu bildirdi. Limitin yenilənməsini gözləyin."
        case .tooCloseToLimit(let usedPercent):
            return "5 saatlıq limit artıq \(usedPercent.formatted(.number.precision(.fractionLength(0...1))))% istifadə olunub; hesabı limitə çatdırmamaq üçün əməliyyat buraxıldı."
        }
    }
}

struct CodexUsageClient {
    var timeoutSeconds: TimeInterval = 300
    func runMeasuredWorkload(
        codexExecutable: URL,
        codexHome: URL,
        requestedWordCount: Int
    ) async throws {
        let workspace = codexHome.appendingPathComponent("Workspace", isDirectory: true)
        try FileManager.default.createDirectory(
            at: workspace,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        let safeWordCount = min(1_200, max(40, requestedWordCount))
        let prompt = """
        Heç bir alət işlətmə və heç bir faylı oxuma və ya dəyişmə. Azərbaycan dilində neytral,
        müstəqil öyrənmənin faydaları haqqında dəqiq \(safeWordCount) sözlük mətn yaz. Yalnız mətni ver.
        """

        let process = Process()
        let responseURL = codexHome.appendingPathComponent("response-\(UUID().uuidString).txt")
        let errorURL = codexHome.appendingPathComponent("error-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: errorURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let errorHandle = try FileHandle(forWritingTo: errorURL)
        defer {
            try? errorHandle.close()
            try? FileManager.default.removeItem(at: responseURL)
            try? FileManager.default.removeItem(at: errorURL)
        }
        process.executableURL = codexExecutable
        process.arguments = [
            "exec",
            "--ephemeral",
            "--skip-git-repo-check",
            "--sandbox", "read-only",
            "--color", "never",
            "--output-last-message", responseURL.path,
            "--cd", workspace.path,
            prompt
        ]

        process.environment = CodexProcess.environment(home: codexHome)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorHandle
        process.standardInput = FileHandle.nullDevice

        defer {
            if process.isRunning { process.terminate() }
        }

        try Task.checkCancellation()
        try process.run()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(timeoutSeconds))
        do {
            while process.isRunning {
                try Task.checkCancellation()
                if clock.now >= deadline { throw CodexUsageError.timeout }
                try await Task.sleep(for: .milliseconds(100))
            }
        } catch {
            CodexProcess.stop(process)
            throw error
        }

        guard process.terminationStatus == 0 else {
            // Never expose raw stderr, which may include credentials or login URLs.
            let diagnostic = (try? String(contentsOf: errorURL, encoding: .utf8))?.lowercased() ?? ""
            if diagnostic.contains("usage_limit_reached") || diagnostic.contains("usage limit") {
                throw CodexUsageError.limitExceeded
            }
            if AuthenticationMessage.requiresLogin(diagnostic) {
                throw CodexUsageError.authenticationFailed
            }
            throw CodexUsageError.processFailed(process.terminationStatus)
        }
        guard let response = try? String(contentsOf: responseURL, encoding: .utf8),
              !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CodexUsageError.noResponse
        }
    }

    static func nextWordCount(
        previousWordCount: Int,
        observedIncrease: Double,
        remainingIncrease: Double
    ) -> Int {
        guard observedIncrease > 0.01 else {
            return min(1_200, max(40, previousWordCount * 2))
        }

        // Aşağı əmsal server ölçmə gecikməsi və hər sorğunun sabit xərci səbəbilə
        // 1 faiz-bənd hədəfini aşmaq ehtimalını azaldır.
        let estimate = Double(previousWordCount) * remainingIncrease / observedIncrease * 0.75
        return min(1_200, max(40, Int(estimate.rounded())))
    }
}
