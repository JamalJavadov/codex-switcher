import Foundation
import LocalAuthentication
import Security

enum KeychainError: LocalizedError {
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .status(let status):
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Naməlum xəta"
            return "Keychain xətası: \(detail) (\(status))"
        }
    }
}

protocol ProfileCredentials {
    func save(_ data: Data, for profileID: UUID) throws
    func load(for profileID: UUID) throws -> Data?
    func delete(for profileID: UUID) throws
    func save(_ data: Data, for profileID: UUID, silently: Bool) throws
    func load(for profileID: UUID, silently: Bool) throws -> Data?
}

extension ProfileCredentials {
    func save(_ data: Data, for profileID: UUID, silently: Bool) throws { try save(data, for: profileID) }
    func load(for profileID: UUID, silently: Bool) throws -> Data? { try load(for: profileID) }
}

struct KeychainStore: ProfileCredentials {
    private let service = "az.camals.codex-account-switcher.credentials"

    func save(_ data: Data, for profileID: UUID) throws {
        try save(data, for: profileID, silently: false)
    }

    func save(_ data: Data, for profileID: UUID, silently: Bool) throws {
        let base = query(for: profileID, silently: silently)

        let updateStatus = SecItemUpdate(
            base as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )

        if updateStatus == errSecItemNotFound {
            var add = base
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let status = SecItemAdd(add as CFDictionary, nil)
            guard status == errSecSuccess else { throw KeychainError.status(status) }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.status(updateStatus)
        }
    }

    func load(for profileID: UUID) throws -> Data? {
        try load(for: profileID, silently: false)
    }

    func load(for profileID: UUID, silently: Bool) throws -> Data? {
        var query = query(for: profileID, silently: silently)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        return result as? Data
    }

    func delete(for profileID: UUID) throws {
        let status = SecItemDelete(query(for: profileID, silently: false) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.status(status)
        }
    }

    private func query(for profileID: UUID, silently: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileID.uuidString
        ]
        if silently {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        return query
    }
}
