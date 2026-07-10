import AppKit
import Foundation

enum CodexManagerError: LocalizedError {
    case executableNotFound
    case loginAlreadyRunning
    case loginFailed
    case loginCancelled
    case credentialsMissing
    case appDidNotQuit

    var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "Codex proqramı tapılmadı. ChatGPT/Codex tətbiqinin /Applications qovluğunda olduğuna əmin olun."
        case .loginAlreadyRunning:
            return "Başqa bir giriş əməliyyatı artıq davam edir."
        case .loginFailed:
            return "Giriş tamamlanmadı. Brauzerdə prosesi yenidən sınayın."
        case .loginCancelled:
            return "Giriş ləğv edildi."
        case .credentialsMissing:
            return "Bu profil üçün saxlanmış giriş məlumatı tapılmadı."
        case .appDidNotQuit:
            return "Codex bağlanmadığı üçün hesab təhlükəsiz dəyişdirilmədi. Açıq işi saxlayıb yenidən sınayın."
        }
    }
}

@MainActor
final class CodexManager {
    private let keychain: KeychainStore
    private let authFiles: AuthFileManager
    private let profileStore: ProfileStore
    private let rateLimitClient = RateLimitClient()
    private var loginProcess: Process?

    init(
        keychain: KeychainStore = KeychainStore(),
        authFiles: AuthFileManager = AuthFileManager(),
        profileStore: ProfileStore = ProfileStore()
    ) {
        self.keychain = keychain
        self.authFiles = authFiles
        self.profileStore = profileStore
    }

    var isCodexRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").isEmpty
    }

    func hasCredentials(for profileID: UUID) -> Bool {
        (try? keychain.load(for: profileID)) != nil
    }

    func importCurrentAuth(for profileID: UUID) throws {
        try keychain.save(authFiles.read(), for: profileID)
    }

    func activate(profileID: UUID, currentProfileID: UUID?) async throws {
        guard let targetData = try keychain.load(for: profileID) else {
            throw CodexManagerError.credentialsMissing
        }

        if isCodexRunning {
            try await quitCodex()
        }

        if let currentProfileID, let currentData = try? authFiles.read() {
            try keychain.save(currentData, for: currentProfileID)
        }

        try authFiles.install(targetData)
        try await openCodex()
    }

    func deleteCredentials(for profileID: UUID) throws {
        try keychain.delete(for: profileID)
    }

    func restartUsingStoredProfile(_ profileID: UUID) async throws {
        guard let data = try keychain.load(for: profileID) else {
            throw CodexManagerError.credentialsMissing
        }
        if isCodexRunning {
            try await quitCodex()
        }
        try authFiles.install(data)
        try await openCodex()
    }

    func fetchRateLimits(for profileID: UUID) async throws -> AccountRateLimits {
        guard let authData = try keychain.load(for: profileID) else {
            throw CodexManagerError.credentialsMissing
        }
        let executable = try codexExecutableURL()
        let usageHome = profileStore.usageDirectory(for: profileID)
        try FileManager.default.createDirectory(
            at: usageHome,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: usageHome) }

        try AuthFileManager(codexHome: usageHome).install(authData)
        let config = Data("cli_auth_credentials_store = \"file\"\n[analytics]\nenabled = false\n".utf8)
        try config.write(to: usageHome.appendingPathComponent("config.toml"), options: [.atomic])
        return try await rateLimitClient.fetch(codexExecutable: executable, codexHome: usageHome)
    }

    func beginBrowserLogin(profileID: UUID) async throws {
        guard loginProcess == nil else { throw CodexManagerError.loginAlreadyRunning }
        let executable = try codexExecutableURL()
        let loginHome = profileStore.loginDirectory(for: profileID)
        try? FileManager.default.removeItem(at: loginHome)
        try FileManager.default.createDirectory(
            at: loginHome,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let config = Data("cli_auth_credentials_store = \"file\"\n".utf8)
        try config.write(to: loginHome.appendingPathComponent("config.toml"), options: [.atomic])

        let process = Process()
        process.executableURL = executable
        process.arguments = ["login"]
        var environment = ProcessInfo.processInfo.environment
        environment["CODEX_HOME"] = loginHome.path
        process.environment = environment
        // Giriş URL-ləri və müvəqqəti kodlar nə fayla, nə də tətbiq loguna yazılır.
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        loginProcess = process

        do {
            try process.run()
        } catch {
            loginProcess = nil
            throw error
        }

        let status = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                process.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        loginProcess = nil

        guard status == 0 else {
            try? FileManager.default.removeItem(at: loginHome)
            throw status == SIGTERM ? CodexManagerError.loginCancelled : CodexManagerError.loginFailed
        }

        let temporaryAuth = AuthFileManager(codexHome: loginHome)
        let data = try temporaryAuth.read()
        try keychain.save(data, for: profileID)
        try? FileManager.default.removeItem(at: loginHome)
    }

    func cancelLogin() {
        if loginProcess?.isRunning == true {
            loginProcess?.terminate()
        }
    }

    private func codexExecutableURL() throws -> URL {
        let candidates = [
            URL(fileURLWithPath: "/Applications/ChatGPT.app/Contents/Resources/codex"),
            URL(fileURLWithPath: "/Applications/Codex.app/Contents/Resources/codex"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex")
        ]
        guard let executable = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw CodexManagerError.executableNotFound
        }
        return executable
    }

    private func quitCodex() async throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
        running.forEach { $0.terminate() }

        for _ in 0..<50 {
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").isEmpty {
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CodexManagerError.appDidNotQuit
    }

    private func openCodex() async throws {
        let candidates = [
            URL(fileURLWithPath: "/Applications/ChatGPT.app"),
            URL(fileURLWithPath: "/Applications/Codex.app")
        ]
        guard let appURL = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw CodexManagerError.executableNotFound
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }
}
