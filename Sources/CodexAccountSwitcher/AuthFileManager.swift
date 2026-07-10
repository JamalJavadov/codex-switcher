import Foundation

enum AuthFileError: LocalizedError {
    case missing
    case invalid

    var errorDescription: String? {
        switch self {
        case .missing:
            return "Aktiv Codex giriş faylı tapılmadı. Əvvəlcə Codex-də hesabınıza daxil olun."
        case .invalid:
            return "Codex giriş faylı boşdur və ya etibarlı JSON deyil."
        }
    }
}

struct AuthFileManager {
    let codexHome: URL

    init(codexHome: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) {
        self.codexHome = codexHome
    }

    var authURL: URL { codexHome.appendingPathComponent("auth.json") }

    func read() throws -> Data {
        guard FileManager.default.fileExists(atPath: authURL.path) else {
            throw AuthFileError.missing
        }
        let data = try Data(contentsOf: authURL)
        try validate(data)
        return data
    }

    func install(_ data: Data) throws {
        try validate(data)
        try FileManager.default.createDirectory(
            at: codexHome,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try data.write(to: authURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: authURL.path)
    }

    func validate(_ data: Data) throws {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any],
              dictionary["auth_mode"] != nil || dictionary["tokens"] != nil || dictionary["OPENAI_API_KEY"] != nil else {
            throw AuthFileError.invalid
        }
    }
}
