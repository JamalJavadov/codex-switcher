import Darwin
import Foundation

enum AuthFileError: LocalizedError {
    case missing
    case invalid
    case unsupportedStore
    case identityUnavailable
    case identityMismatch
    case changed

    var errorDescription: String? {
        switch self {
        case .missing: "Aktiv Codex girişi tapılmadı."
        case .invalid: "Codex giriş faylı natamamdır və ya dəstəklənən ChatGPT girişi deyil."
        case .unsupportedStore: "Bu Codex girişi üçün fayl əsaslı autentifikasiya təsdiqlənmədi. Hesab dəyişdirilmədi."
        case .identityUnavailable: "Hesabın və workspace-in kimliyini təsdiqləmək mümkün olmadı."
        case .identityMismatch: "Giriş seçilmiş profilin hesabına və workspace-inə uyğun gəlmir."
        case .changed: "Codex giriş faylı başqa proses tərəfindən dəyişdirildi. Yenidən sinxronlaşdırın."
        }
    }
}

struct AuthFileManager {
    let codexHome: URL

    init(codexHome: URL = Self.defaultHome) {
        self.codexHome = codexHome
    }

    static var defaultHome: URL {
        if let home = ProcessInfo.processInfo.environment["CODEX_HOME"], home.hasPrefix("/") {
            return URL(fileURLWithPath: home, isDirectory: true).resolvingSymlinksInPath()
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }

    var authURL: URL { codexHome.appendingPathComponent("auth.json") }

    func read() throws -> Data {
        let data: Data
        do {
            data = try Data(contentsOf: authURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            throw AuthFileError.missing
        }
        try validate(data)
        return data
    }

    func readIfPresent() throws -> Data? {
        do { return try read() }
        catch AuthFileError.missing { return nil }
    }

    func identity(from data: Data) throws -> CodexAccountIdentity {
        let tokens = try chatGPTTokens(in: data)
        let claims = [tokens["id_token"], tokens["access_token"]].compactMap { token in
            (token as? String).flatMap(jwtClaims)
        }
        let authClaims = claims.compactMap { $0["https://api.openai.com/auth"] as? [String: Any] }
        let profileClaims = claims.compactMap { $0["https://api.openai.com/profile"] as? [String: Any] }
        let workspace = cleanString(tokens["account_id"])
            ?? firstString("chatgpt_account_id", in: authClaims + claims)
        let user = firstString("chatgpt_user_id", in: authClaims + claims)
            ?? firstString("sub", in: claims)
        return CodexAccountIdentity(
            stableID: workspace,
            email: firstString("email", in: claims + profileClaims),
            userID: user
        )
    }

    func verifiedIdentity(from data: Data) throws -> CodexAccountIdentity {
        let identity = try identity(from: data)
        guard identity.key != nil else { throw AuthFileError.identityUnavailable }
        return identity
    }

    func install(_ data: Data) throws {
        try validate(data)
        try PrivateFile.write(data, to: authURL)
    }

    func restore(_ data: Data?, replacing expected: Data) throws {
        guard try readIfPresent() == expected else { throw AuthFileError.changed }
        if let data { try install(data) }
        else { try FileManager.default.removeItem(at: authURL) }
    }

    func validate(_ data: Data) throws {
        _ = try chatGPTTokens(in: data)
    }

    private func chatGPTTokens(in data: Data) throws -> [String: Any] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              root["auth_mode"] == nil || root["auth_mode"] as? String == "chatgpt",
              let tokens = root["tokens"] as? [String: Any],
              cleanString(tokens["access_token"]) != nil,
              cleanString(tokens["refresh_token"]) != nil,
              cleanString(tokens["id_token"]) != nil else {
            throw AuthFileError.invalid
        }
        return tokens
    }

    private func firstString(_ key: String, in claims: [[String: Any]]) -> String? {
        claims.lazy.compactMap { cleanString($0[key]) }.first
    }

    private func cleanString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private func jwtClaims(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
