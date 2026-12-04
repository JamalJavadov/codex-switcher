import Foundation

enum AccountConsumptionOutcome: Sendable {
    case completed(AccountProfile, LimitConsumptionResult)
    case failed(AccountProfile, String)
    case stopped(AccountProfile)
}

@MainActor
struct AccountConsumptionBatchRunner {
    func run(
        profiles: [AccountProfile],
        consume: @escaping @MainActor @Sendable (AccountProfile) async -> AccountConsumptionOutcome,
        completed: (AccountConsumptionOutcome) -> Void
    ) async {
        // Each account has its own credentials, temporary home and measured baseline.
        // A slow or unavailable account must not prevent the others from starting.
        await withTaskGroup(of: AccountConsumptionOutcome.self) { group in
            for profile in profiles {
                group.addTask { await consume(profile) }
            }
            for await outcome in group {
                completed(outcome)
            }
        }
    }
}
