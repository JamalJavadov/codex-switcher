import Foundation
import Testing
@testable import CodexAccountSwitcher

private let account = CodexAccountIdentity.Key(workspace: "workspace", user: "user")

private func limits(
    used: Double, at now: Date, reset: Date? = nil
) -> AccountRateLimits {
    AccountRateLimits(
        primary: .init(usedPercent: used, windowDurationMins: 300, resetsAt: reset?.timeIntervalSince1970),
        secondary: .init(usedPercent: 10, windowDurationMins: 10_080, resetsAt: nil),
        planType: "plus", fetchedAt: now
    )
}

@MainActor @Test func automaticPollsUseKnownResetTimesAndBackOffAfterFailures() {
    let monitor = AutomaticLimitMonitor()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now.addingTimeInterval(40)
    monitor.observe(limits(used: 0, at: now), for: account, at: now)
    #expect(!monitor.isDue(account, at: now.addingTimeInterval(89)))
    #expect(monitor.isDue(account, at: now.addingTimeInterval(90)))
    let accounts = (1...10).map { CodexAccountIdentity.Key(workspace: "w\($0)", user: "u\($0)") }
    for key in accounts {
        #expect(monitor.isDue(key, at: now))
        monitor.observe(limits(used: 10, at: now, reset: reset), for: key, at: now)
        #expect(!monitor.isDue(key, at: now.addingTimeInterval(39)))
        #expect(monitor.isDue(key, at: reset))
    }
    monitor.observe(limits(used: 10, at: reset, reset: reset), for: account, at: reset)
    #expect(monitor.isDue(account, at: reset.addingTimeInterval(15)))
    for interval in [60.0, 120.0, 240.0, 300.0, 300.0] {
        monitor.deferAfterFailure(for: account, at: reset)
        #expect(!monitor.isDue(account, at: reset.addingTimeInterval(interval - 1)))
        #expect(monitor.isDue(account, at: reset.addingTimeInterval(interval)))
    }
    monitor.observe(limits(used: 20, at: now, reset: now.addingTimeInterval(3_600)), for: account, at: now)
    #expect(monitor.isDue(account, at: now.addingTimeInterval(90)))
}
