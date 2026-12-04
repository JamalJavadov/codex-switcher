import Foundation

enum CodexManagerError: LocalizedError {
    case executableNotFound
    case loginAlreadyRunning
    case loginFailed
    case loginCancelled
    case loginTimeout
    case credentialsMissing
    case appDidNotQuit
    case otherCodexRunning
    case unknownCurrentAccount
    case duplicateProfile
    case recoveryRequired
    case unexpectedEmail

    var errorDescription: String? {
        switch self {
        case .executableNotFound: "Uyğun Codex tətbiqi və ya CLI tapılmadı."
        case .loginAlreadyRunning: "Başqa bir giriş əməliyyatı davam edir."
        case .loginFailed: "Brauzerdə giriş tamamlanmadı."
        case .loginCancelled: "Giriş ləğv edildi."
        case .loginTimeout: "Brauzer girişi üçün vaxt bitdi."
        case .credentialsMissing: "Profilin Keychain giriş məlumatı tapılmadı."
        case .appDidNotQuit: "Codex hələ açıqdır. İşinizi saxlayın, Codex-i bağlayın və yenidən sınayın."
        case .otherCodexRunning: "Codex CLI və ya server prosesi hələ işləyir. İşinizi bitirib həmin sessiyanı bağlayın və yenidən sınayın."
        case .unknownCurrentAccount: "Cari hesabın təhlükəsiz nüsxəsi müəyyən edilmədi. Əvvəl Sinxronlaşdır düyməsini istifadə edin."
        case .duplicateProfile: "Bu hesab və workspace artıq başqa profildə saxlanılıb."
        case .unexpectedEmail: "Brauzerdə seçilən e-poçt kartdakı e-poçta uyğun gəlmir."
        case .recoveryRequired: "Keçid tamamlanmadı. Növbəti keçiddən əvvəl cari hesabı sinxronlaşdırın."
        }
    }
}

enum CurrentAccountSyncResult: Equatable {
    case matched(profileID: UUID, detectedEmail: String?)
    case notSaved(detectedEmail: String?)
}

@MainActor
final class CodexManager {
    private let keychain: any ProfileCredentials
    private let authFiles: AuthFileManager
    private let profileStore: ProfileStore
    private let installation: any CodexDesktop
    private let rateLimitClient = RateLimitClient()
    private let usageClient = CodexUsageClient()
    private var loginProcess: Process?
    private var loginCancelled = false

    init(
        keychain: any ProfileCredentials = KeychainStore(),
        authFiles: AuthFileManager = AuthFileManager(),
        profileStore: ProfileStore = ProfileStore(),
        installation: any CodexDesktop = CodexInstallation()
    ) {
        self.keychain = keychain
        self.authFiles = authFiles
        self.profileStore = profileStore
        self.installation = installation
    }

    var isCodexRunning: Bool { installation.isRunning }

    func identity(for profileID: UUID, silently: Bool = false) throws -> CodexAccountIdentity? {
        try keychain.load(for: profileID, silently: silently).map { try authFiles.verifiedIdentity(from: $0) }
    }

    func activeIdentity() throws -> CodexAccountIdentity? {
        try authFiles.requireFileStore()
        return try authFiles.readIfPresent().map { try authFiles.verifiedIdentity(from: $0) }
    }

    func currentAuth() throws -> Data {
        try authFiles.requireFileStore()
        let data = try authFiles.read()
        _ = try authFiles.verifiedIdentity(from: data)
        return data
    }

    func addCredentials(_ data: Data, for id: UUID, existing: [UUID: CodexAccountIdentity]) throws {
        let identity = try authFiles.verifiedIdentity(from: data)
        guard !existing.values.contains(where: { $0.matches(identity) }) else {
            throw CodexManagerError.duplicateProfile
        }
        try keychain.save(data, for: id)
    }

    func synchronizeCurrentAccount(
        with profiles: [UUID: CodexAccountIdentity], preferred: UUID?
    ) throws -> CurrentAccountSyncResult {
        let data = try currentAuth()
        let identity = try authFiles.verifiedIdentity(from: data)
        let matches = matching(identity, in: profiles)
        if let id = matches.first(where: { $0 == preferred }) ?? matches.first {
            try preserveNewest(data, for: matches, matching: identity)
            return .matched(profileID: id, detectedEmail: identity.email)
        }
        return .notSaved(detectedEmail: identity.email)
    }

    func activate(profileID: UUID, known: [UUID: CodexAccountIdentity]) async throws {
        let target = try storedAuth(for: profileID)
        let identity = try authFiles.verifiedIdentity(from: target)
        guard known[profileID]?.matches(identity) == true else { throw AuthFileError.identityMismatch }
        let newest = try newestStoredAuth(for: profileID, identity: identity, known: known)
        try await switchAccount(to: newest, identity: identity, known: known, renew: nil)
    }

    func renew(profileID: UUID, with data: Data, known: [UUID: CodexAccountIdentity]) async throws {
        let identity = try authFiles.verifiedIdentity(from: data)
        let previous = try storedAuth(for: profileID)
        guard try authFiles.verifiedIdentity(from: previous).matches(identity) else {
            throw AuthFileError.identityMismatch
        }
        if try activeIdentity()?.matches(identity) == true {
            try await switchAccount(to: data, identity: identity, known: known, renew: profileID)
        } else {
            try keychain.save(data, for: profileID)
        }
    }

    func repairDuplicate(
        profileID: UUID, expectedEmail: String, with data: Data, known: [UUID: CodexAccountIdentity]
    ) throws {
        let previous = try authFiles.verifiedIdentity(from: storedAuth(for: profileID))
        guard matching(previous, in: known).contains(where: { $0 != profileID }) else {
            throw AuthFileError.identityMismatch
        }
        let replacement = try authFiles.verifiedIdentity(from: data)
        guard replacement.email?.caseInsensitiveCompare(expectedEmail) == .orderedSame else {
            throw CodexManagerError.unexpectedEmail
        }
        guard !known.values.contains(where: { $0.matches(replacement) }) else {
            throw CodexManagerError.duplicateProfile
        }
        try keychain.save(data, for: profileID)
    }

    private func switchAccount(
        to target: Data, identity: CodexAccountIdentity, known: [UUID: CodexAccountIdentity], renew: UUID?
    ) async throws {
        try authFiles.requireFileStore()
        let previousIdentity = try activeIdentity()
        if let previousIdentity, matching(previousIdentity, in: known).isEmpty {
            throw CodexManagerError.unknownCurrentAccount
        }
        if renew == nil, previousIdentity?.matches(identity) == true { return }

        let app = try installation.desktop()
        let wasRunning = isCodexRunning
        var previous: Data?
        var installed: Data?
        do {
            try await installation.quit()
            try authFiles.requireFileStore()
            previous = try authFiles.readIfPresent()
            if let previous {
                let current = try authFiles.verifiedIdentity(from: previous)
                guard let previousIdentity, current.matches(previousIdentity) else { throw AuthFileError.changed }
                let matches = matching(current, in: known)
                guard !matches.isEmpty else { throw CodexManagerError.unknownCurrentAccount }
                try preserveNewest(previous, for: matches, matching: current)
            } else if previousIdentity != nil {
                throw AuthFileError.changed
            }
            try installation.requireNoOtherWriters()
            guard try authFiles.readIfPresent() == previous else { throw AuthFileError.changed }
            try authFiles.install(target)
            installed = target
            try await installation.open(app, codexHome: authFiles.codexHome)
            guard try activeIdentity()?.matches(identity) == true else { throw AuthFileError.changed }
            if let renew { try keychain.save(target, for: renew) }
        } catch {
            if let installed {
                do {
                    if isCodexRunning { try await installation.quit() }
                    try installation.requireNoOtherWriters()
                    try authFiles.restore(previous, replacing: installed)
                } catch {
                    throw CodexManagerError.recoveryRequired
                }
            }
            if wasRunning, !isCodexRunning { try? await installation.open(app, codexHome: authFiles.codexHome) }
            throw error
        }
    }

    func deleteCredentials(for profileID: UUID) throws { try keychain.delete(for: profileID) }

    func fetchRateLimits(
        for profileID: UUID, known: [UUID: CodexAccountIdentity], silently: Bool = false
    ) async throws -> AccountRateLimits {
        try await withUsageHome(for: profileID, known: known, silently: silently) { executable, home, identity in
            try await self.rateLimitClient.fetch(
                codexExecutable: executable, codexHome: home, expectedWorkspace: identity.stableID
            )
        }
    }

    func consumeResetCredit(
        for profileID: UUID, known: [UUID: CodexAccountIdentity], idempotencyKey: UUID
    ) async throws -> ResetCreditOutcome {
        try await withUsageHome(for: profileID, known: known, silently: false) { executable, home, _ in
            try await self.rateLimitClient.consumeResetCredit(
                codexExecutable: executable, codexHome: home, idempotencyKey: idempotencyKey
            )
        }
    }

    func consumeFiveHourLimit(
        for profileID: UUID,
        known: [UUID: CodexAccountIdentity],
        shouldStop: () -> Bool,
        progress: (AccountRateLimits, Int, Double) -> Void
    ) async throws -> LimitConsumptionResult {
        try await withUsageHome(for: profileID, known: known, silently: false) { executable, home, identity in
            try await LimitConsumptionRunner(maximumWorkloads: 12, maximumDuration: 600, maximumUnchangedWorkloads: 6).run(
                fetch: {
                    try await self.rateLimitClient.fetch(
                        codexExecutable: executable, codexHome: home, expectedWorkspace: identity.stableID
                    )
                },
                work: { words in
                    try await self.usageClient.runMeasuredWorkload(
                        codexExecutable: executable, codexHome: home, requestedWordCount: words
                    )
                },
                pause: { seconds in try await Task.sleep(for: .seconds(seconds)) },
                shouldStop: shouldStop,
                progress: progress
            )
        }
    }

    private func withUsageHome<T>(
        for profileID: UUID,
        known: [UUID: CodexAccountIdentity],
        silently: Bool,
        operation: (URL, URL, CodexAccountIdentity) async throws -> T
    ) async throws -> T {
        let stored = try storedAuth(for: profileID, silently: silently)
        let identity = try authFiles.verifiedIdentity(from: stored)
        guard known[profileID]?.matches(identity) == true else { throw AuthFileError.identityMismatch }
        let storedLatest = try newestStoredAuth(for: profileID, identity: identity, known: known, silently: silently)
        let active = try? currentAuth()
        let data = if let active, (try? authFiles.verifiedIdentity(from: active).matches(identity)) == true {
            newest(active, storedLatest)
        } else { storedLatest }
        let executable = try installation.executable()
        let home = profileStore.usageDirectory(for: profileID)
        let isolated = AuthFileManager(codexHome: home)
        defer { try? FileManager.default.removeItem(at: home) }
        try prepare(home)
        try isolated.install(data)
        let result: Result<T, Error>
        do { result = .success(try await operation(executable, home, identity)) }
        catch { result = .failure(error) }

        let updated = try isolated.read()
        if updated != data || data != stored {
            guard try isolated.verifiedIdentity(from: updated).matches(identity) else {
                throw AuthFileError.identityMismatch
            }
            if try keychain.load(for: profileID, silently: silently) == stored {
                let latest = try? currentAuth()
                if let latest, latest != active, (try? authFiles.verifiedIdentity(from: latest).matches(identity)) == true {
                    try keychain.save(newest(latest, updated), for: profileID, silently: silently)
                } else {
                    try keychain.save(updated, for: profileID, silently: silently)
                }
            }
        }
        return try result.get()
    }

    func beginBrowserLogin(profileID: UUID) async throws -> Data {
        guard loginProcess == nil else { throw CodexManagerError.loginAlreadyRunning }
        let executable = try installation.executable()
        let home = profileStore.loginDirectory(for: profileID)
        defer { try? FileManager.default.removeItem(at: home) }
        try prepare(home)

        let process = Process()
        process.executableURL = executable
        process.arguments = ["login"]
        process.currentDirectoryURL = home
        process.environment = CodexProcess.environment(home: home)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        loginCancelled = false
        loginProcess = process
        defer {
            CodexProcess.stop(process)
            loginProcess = nil
        }
        try process.run()
        let deadline = ContinuousClock.now.advanced(by: .seconds(300))
        while process.isRunning {
            if loginCancelled { throw CodexManagerError.loginCancelled }
            if ContinuousClock.now >= deadline { throw CodexManagerError.loginTimeout }
            try await Task.sleep(for: .milliseconds(100))
        }
        if loginCancelled { throw CodexManagerError.loginCancelled }
        guard process.terminationStatus == 0 else { throw CodexManagerError.loginFailed }
        let data = try AuthFileManager(codexHome: home).read()
        _ = try authFiles.verifiedIdentity(from: data)
        return data
    }

    func cancelLogin() { loginCancelled = true }

    private func storedAuth(for id: UUID, silently: Bool = false) throws -> Data {
        guard let data = try keychain.load(for: id, silently: silently) else { throw CodexManagerError.credentialsMissing }
        return data
    }

    private func matching(_ identity: CodexAccountIdentity, in profiles: [UUID: CodexAccountIdentity]) -> [UUID] {
        profiles.filter { $0.value.matches(identity) }.keys.sorted { $0.uuidString < $1.uuidString }
    }

    private func newestStoredAuth(
        for profileID: UUID, identity: CodexAccountIdentity, known: [UUID: CodexAccountIdentity], silently: Bool = false
    ) throws -> Data {
        var result = try storedAuth(for: profileID, silently: silently)
        for id in matching(identity, in: known) where id != profileID {
            let candidate = try storedAuth(for: id, silently: silently)
            guard try authFiles.verifiedIdentity(from: candidate).matches(identity) else {
                throw AuthFileError.identityMismatch
            }
            result = newest(result, candidate)
        }
        return result
    }

    private func preserveNewest(_ current: Data, for ids: [UUID], matching identity: CodexAccountIdentity) throws {
        for id in ids {
            let stored = try storedAuth(for: id)
            guard try authFiles.verifiedIdentity(from: stored).matches(identity) else {
                throw AuthFileError.identityMismatch
            }
            if newest(current, stored) != stored { try keychain.save(current, for: id) }
        }
    }

    private func newest(_ preferred: Data, _ fallback: Data) -> Data {
        func date(_ data: Data) -> Date? {
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard let value = root?["last_refresh"] as? String else { return nil }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions.insert(.withFractionalSeconds)
            return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        }
        if let newer = date(fallback), newer > (date(preferred) ?? .distantPast) { return fallback }
        return preferred
    }

    private func prepare(_ home: URL) throws {
        let config = Data("cli_auth_credentials_store = \"file\"\n[features]\ndaemon_auto_start = false\n[analytics]\nenabled = false\n".utf8)
        try PrivateFile.write(config, to: home.appendingPathComponent("config.toml"))
    }
}
