import Foundation
import Security

enum ProfileComparison {
    static func run(_ arguments: [String]) {
        guard arguments.count == 2, let first = UUID(uuidString: arguments[0]),
              let second = UUID(uuidString: arguments[1]), first != second else {
            print("Supply two distinct profile IDs.")
            return
        }

        SecKeychainSetUserInteractionAllowed(false)
        let credentials = KeychainStore()
        let auth = AuthFileManager()
        do {
            let a = try credentials.load(for: first).map(auth.verifiedIdentity)
            let b = try credentials.load(for: second).map(auth.verifiedIdentity)
            guard let a = a?.key, let b = b?.key else {
                print("Profile comparison unavailable: missing credentials.")
                return
            }
            if a == b { print("Same account and workspace.") }
            else if a.workspace == b.workspace { print("Different accounts in the same workspace.") }
            else if a.user == b.user { print("Same user in different workspaces.") }
            else { print("Different accounts and workspaces.") }
        } catch KeychainError.status(let code) {
            print("Profile comparison unavailable: Keychain status \(code).")
        } catch {
            print("Profile comparison unavailable: unverified identity.")
        }
    }
}
