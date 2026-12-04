import Darwin
import Foundation

struct ProfileStore {
    let rootURL: URL
    private let stateURL: URL

    init(fileManager: FileManager = .default) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.init(rootURL: support.appendingPathComponent("Codex Account Switcher", isDirectory: true))
    }

    init(rootURL: URL) {
        self.rootURL = rootURL
        self.stateURL = rootURL.appendingPathComponent("state.json")
    }

    func load() throws -> PersistedState {
        do { return try decode(Data(contentsOf: stateURL)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return try backupData().map(decode) ?? PersistedState()
        }
    }

    func save(_ state: PersistedState) throws {
        let previous: Data?
        do { previous = try Data(contentsOf: stateURL) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { previous = nil }
        if let previous {
            _ = try decode(previous)
            try PrivateFile.write(previous, to: backupURL)
        }
        try PrivateFile.write(try JSONEncoder.codexSwitcher.encode(state), to: stateURL)
    }

    func loginDirectory(for id: UUID) -> URL {
        rootURL
            .appendingPathComponent("Login", isDirectory: true)
            .appendingPathComponent("\(id.uuidString)-\(UUID().uuidString)", isDirectory: true)
    }

    func usageDirectory(for id: UUID) -> URL {
        rootURL
            .appendingPathComponent("Usage", isDirectory: true)
            .appendingPathComponent("\(id.uuidString)-\(UUID().uuidString)", isDirectory: true)
    }
    func lock() throws -> ProfileStoreLock {
        try FileManager.default.createDirectory(
            at: rootURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        return try ProfileStoreLock(url: rootURL.appendingPathComponent("state.lock"))
    }

    private var backupURL: URL { rootURL.appendingPathComponent("state.backup.json") }

    private func backupData() throws -> Data? {
        do { return try Data(contentsOf: backupURL) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    private func decode(_ data: Data) throws -> PersistedState {
        let state = try JSONDecoder.codexSwitcher.decode(PersistedState.self, from: data)
        guard Set(state.profiles.map(\.id)).count == state.profiles.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return state
    }
}

final class ProfileStoreLock {
    private let descriptor: Int32

    init(url: URL) throws {
        let file = open(url.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            close(file)
            throw ProfileStoreError.alreadyOpen
        }
        descriptor = file
    }

    deinit { close(descriptor) }
}

enum ProfileStoreError: LocalizedError {
    case alreadyOpen

    var errorDescription: String? { "Switcher-in başqa nüsxəsi profil faylını istifadə edir." }
}

extension JSONEncoder {
    static var codexSwitcher: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }
}

extension JSONDecoder {
    static var codexSwitcher: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}
