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
        guard FileManager.default.fileExists(atPath: stateURL.path) else {
            return PersistedState()
        }
        let data = try Data(contentsOf: stateURL)
        return try JSONDecoder.codexSwitcher.decode(PersistedState.self, from: data)
    }

    func save(_ state: PersistedState) throws {
        try FileManager.default.createDirectory(
            at: rootURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let data = try JSONEncoder.codexSwitcher.encode(state)
        try data.write(to: stateURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    }

    func loginDirectory(for id: UUID) -> URL {
        rootURL
            .appendingPathComponent("Login", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func usageDirectory(for id: UUID) -> URL {
        rootURL
            .appendingPathComponent("Usage", isDirectory: true)
            .appendingPathComponent("\(id.uuidString)-\(UUID().uuidString)", isDirectory: true)
    }

    func clearTemporaryDirectories() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: rootURL.appendingPathComponent("Usage", isDirectory: true))
        try? fileManager.removeItem(at: rootURL.appendingPathComponent("Login", isDirectory: true))
    }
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
