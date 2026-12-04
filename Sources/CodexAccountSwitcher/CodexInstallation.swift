import Darwin
import AppKit
import Foundation

@MainActor
protocol CodexDesktop {
    var isRunning: Bool { get }
    func desktop() throws -> URL
    func executable() throws -> URL
    func requireNoOtherWriters() throws
    func quit() async throws
    func open(_ app: URL, codexHome: URL) async throws
}

@MainActor
struct CodexInstallation: CodexDesktop {
    static let bundleID = "com.openai.codex"

    var isRunning: Bool { !running.isEmpty }

    private var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID)
    }

    func desktop() throws -> URL {
        let candidates = running.compactMap(\.bundleURL) + [
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID),
            URL(fileURLWithPath: "/Applications/ChatGPT.app"),
            URL(fileURLWithPath: "/Applications/Codex.app")
        ].compactMap { $0 }
        guard let url = candidates.first(where: { Bundle(url: $0)?.bundleIdentifier == Self.bundleID }) else {
            throw CodexManagerError.executableNotFound
        }
        return url
    }

    func executable() throws -> URL {
        let bundled = (try? desktop()).map { app in
            ["codex-cli/bin/codex", "codex-cli/CodexCLI.app/Contents/MacOS/codex", "codex"].map {
                app.appendingPathComponent("Contents/Resources/\($0)")
            }
        } ?? []
        let local = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex")
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").filter {
            $0.hasPrefix("/")
        }.map { URL(fileURLWithPath: String($0)).appendingPathComponent("codex") }
        let fallback = [local, URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
                        URL(fileURLWithPath: "/usr/local/bin/codex")]
        guard let url = (bundled + path + fallback).first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) else { throw CodexManagerError.executableNotFound }
        return url
    }

    func requireNoOtherWriters() throws {
        if try !Self.codexProcessIDs().isEmpty { throw CodexManagerError.otherCodexRunning }
    }

    func quit() async throws {
        try await CodexAppQuitter<NSRunningApplication>(
            runningApplications: { self.running },
            pause: { try await Task.sleep(for: .milliseconds(100)) }
        ).quit()
        // Give Desktop time to shut down its children without interrupting CLI sessions.
        for _ in 0..<30 {
            if try Self.codexProcessIDs().isEmpty { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        try requireNoOtherWriters()
    }

    static func codexProcessIDs() throws -> [pid_t] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-x", "-U", String(getuid()), "-o", "pid=", "-o", "ppid=", "-o", "stat=", "-o", "comm="]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let lines = String(data: data, encoding: .utf8) else {
            throw CodexManagerError.otherCodexRunning
        }
        return parseCodexProcessIDs(lines, ownPID: getpid())
    }

    nonisolated static func parseCodexProcessIDs(_ psOutput: String, ownPID: pid_t) -> [pid_t] {
        let names: Set<String> = ["codex", "codex-aarch64-apple-darwin", "codex-x86_64-apple-darwin"]
        return psOutput.split(separator: "\n").compactMap { line in
            let fields = line.split(maxSplits: 3, whereSeparator: \.isWhitespace)
            guard fields.count == 4, let pid = pid_t(fields[0]), let ppid = pid_t(fields[1]),
                  !fields[2].hasPrefix("Z"), pid != ownPID, ppid != ownPID,
                  names.contains(URL(fileURLWithPath: String(fields[3])).lastPathComponent)
            else { return nil }
            return pid
        }
    }

    func open(_ app: URL, codexHome: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if codexHome != FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex") {
            config.environment = ["CODEX_HOME": codexHome.path]
        }
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }
}

extension AuthFileManager {
    func requireFileStore() throws {
        let files = [
            codexHome.appendingPathComponent("config.toml"),
            codexHome.appendingPathComponent("requirements.toml"),
            URL(fileURLWithPath: "/Library/Application Support/OpenAI/Codex/requirements.toml"),
            URL(fileURLWithPath: "/etc/codex/requirements.toml")
        ]
        for url in files {
            let config: String
            do { config = try String(contentsOf: url, encoding: .utf8) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile { continue }
            for line in config.split(separator: "\n") {
                let fields = line.split(separator: "=", maxSplits: 1).map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard fields.count == 2,
                      fields[0].trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) == "cli_auth_credentials_store"
                else { continue }
                let value = fields[1].split(separator: "#", maxSplits: 1).first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard value == "\"file\"" || value == "'file'" else { throw AuthFileError.unsupportedStore }
            }
        }
    }
}
