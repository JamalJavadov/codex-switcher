import AppKit
import Foundation

@MainActor
protocol QuitManagedApplication: AnyObject {
    @discardableResult func terminate() -> Bool
}

extension NSRunningApplication: QuitManagedApplication {}

@MainActor
struct CodexAppQuitter<Application: QuitManagedApplication> {
    let runningApplications: () -> [Application]
    let pause: () async throws -> Void
    var gracefulAttempts = 50

    func quit() async throws {
        runningApplications().forEach { _ = $0.terminate() }
        for _ in 0..<gracefulAttempts {
            if runningApplications().isEmpty { return }
            try await pause()
        }
        guard runningApplications().isEmpty else { throw CodexManagerError.appDidNotQuit }
    }
}
