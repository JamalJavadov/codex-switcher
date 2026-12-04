import Foundation
import Testing
@testable import CodexAccountSwitcher

@MainActor
private final class BatchConsumptionFixture {
    var started: [UUID] = []
    var finished: [UUID] = []
    var startedBeforeSlowAccountFinished: [UUID] = []
    let slowID: UUID
    let failedID: UUID

    init(slowID: UUID, failedID: UUID) {
        self.slowID = slowID
        self.failedID = failedID
    }

    func consume(_ profile: AccountProfile) async -> AccountConsumptionOutcome {
        started.append(profile.id)
        if profile.id == slowID {
            try? await Task.sleep(for: .milliseconds(100))
            startedBeforeSlowAccountFinished = started
        }
        if profile.id == failedID {
            return .failed(profile, AuthenticationMessage.loginRequired)
        }
        return .completed(profile, LimitConsumptionResult(
            beforeUsedPercent: 10, afterUsedPercent: 11, requestedIncrease: 1, workloadCount: 1
        ))
    }

    func record(_ outcome: AccountConsumptionOutcome) {
        switch outcome {
        case .completed(let profile, _), .failed(let profile, _), .stopped(let profile):
            finished.append(profile.id)
        }
    }
}

@MainActor @Test func slowOrInvalidAccountDoesNotBlockOtherAccounts() async {
    let profiles = [AccountProfile(name: "Slow", accountLabel: "", colorHex: ProfileColor.blue.rawValue),
                    AccountProfile(name: "Expired", accountLabel: "", colorHex: ProfileColor.blue.rawValue),
                    AccountProfile(name: "Available", accountLabel: "", colorHex: ProfileColor.blue.rawValue)]
    let fixture = BatchConsumptionFixture(slowID: profiles[0].id, failedID: profiles[1].id)
    await AccountConsumptionBatchRunner().run(
        profiles: profiles,
        consume: { await fixture.consume($0) },
        completed: { fixture.record($0) }
    )
    #expect(Set(fixture.startedBeforeSlowAccountFinished) == Set(profiles.map(\.id)))
    #expect(Set(fixture.finished) == Set(profiles.map(\.id)))
    #expect(fixture.finished.last == profiles[0].id)
    #expect(fixture.finished.count == profiles.count)
}

@MainActor @Test func emptyBatchSubmitsNoWork() async {
    var calls = 0
    await AccountConsumptionBatchRunner().run(profiles: [], consume: { profile in
        calls += 1
        return .stopped(profile)
    }, completed: { _ in calls += 1 })
    #expect(calls == 0)
}
