import Foundation

@MainActor
final class AutomaticLimitMonitor {
    static let tick: Duration = .seconds(15)

    private var nextCheck: [CodexAccountIdentity.Key: Date] = [:]
    private var consecutiveFailures: [CodexAccountIdentity.Key: Int] = [:]

    func isDue(_ key: CodexAccountIdentity.Key, at now: Date) -> Bool {
        now >= nextCheck[key, default: .distantPast]
    }

    func retainPolls(for keys: Set<CodexAccountIdentity.Key>) {
        nextCheck = nextCheck.filter { keys.contains($0.key) }
        consecutiveFailures = consecutiveFailures.filter { keys.contains($0.key) }
    }

    func observe(_ limits: AccountRateLimits, for key: CodexAccountIdentity.Key, at now: Date) {
        consecutiveFailures[key] = nil
        guard let window = limits.fiveHourWindow else {
            nextCheck[key] = now.addingTimeInterval(300)
            return
        }
        let regularPoll = now.addingTimeInterval(90)
        if let reset = window.resetDate, window.usedPercent > 0 {
            nextCheck[key] = max(now.addingTimeInterval(15), min(regularPoll, reset))
        } else {
            nextCheck[key] = regularPoll
        }
    }

    func deferAfterFailure(for key: CodexAccountIdentity.Key, at now: Date) {
        let failures = min(consecutiveFailures[key, default: 0] + 1, 4)
        consecutiveFailures[key] = failures
        nextCheck[key] = now.addingTimeInterval(min(300, 30 * pow(2, Double(failures))))
    }
}
