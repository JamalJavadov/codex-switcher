import Foundation

/// A measured loop, independent of Keychain and real Codex processes for regression tests.
@MainActor
struct LimitConsumptionRunner {
    // The caller sets the budget for a production batch.
    var maximumWorkloads: Int? = nil
    var maximumDuration: TimeInterval? = nil
    var maximumUnchangedWorkloads: Int? = nil
    var now: () -> Date = { Date() }

    func run(
        fetch: () async throws -> AccountRateLimits,
        work: (Int) async throws -> Void,
        pause: (Int) async throws -> Void,
        shouldStop: () -> Bool = { false },
        progress: (AccountRateLimits, Int, Double) -> Void = { _, _, _ in }
    ) async throws -> LimitConsumptionResult {
        let initial = try await fetch()
        var window = try validatedWindow(initial)
        try checkOtherAllowance(initial)
        guard window.usedPercent <= 99 else {
            throw CodexUsageError.tooCloseToLimit(window.usedPercent)
        }
        let baseline = window.usedPercent
        let deadline = maximumDuration.map { now().addingTimeInterval($0) }
        var count = 0
        var unchanged = 0
        var words = 160
        var latest = initial
        progress(latest, count, 0)

        func result() -> LimitConsumptionResult {
            LimitConsumptionResult(beforeUsedPercent: baseline, afterUsedPercent: window.usedPercent,
                                   requestedIncrease: 1, workloadCount: count)
        }

        while !result().reachedTarget {
            try Task.checkCancellation()
            if shouldStop() { throw CancellationError() }
            if let maximumWorkloads, count >= maximumWorkloads { return result() }
            if let deadline, now() >= deadline { return result() }
            try checkOtherAllowance(latest)
            let previous = window
            guard let reset = previous.resetDate, reset > now() else {
                throw CodexUsageError.windowChanged
            }

            try await work(words)
            count += 1
            // Wait for accounting to settle before submitting more billable work.
            // Poll even after the first positive delta; it may be only a partial update.
            for seconds in [3, 5, 7] {
                try await pause(seconds)
                latest = try await fetch()
                let next = try validatedWindow(latest)
                guard next.usedPercent >= window.usedPercent,
                      sameWindow(window, next) else {
                    throw CodexUsageError.windowChanged
                }
                window = next
                progress(latest, count, window.usedPercent - baseline)
                if result().reachedTarget { return result() }
                if shouldStop() { throw CancellationError() }
            }
            unchanged = window.usedPercent > previous.usedPercent ? 0 : unchanged + 1
            if let maximumUnchangedWorkloads, unchanged >= maximumUnchangedWorkloads { return result() }
            words = CodexUsageClient.nextWordCount(
                previousWordCount: words,
                observedIncrease: window.usedPercent - previous.usedPercent,
                remainingIncrease: max(0, 1 - (window.usedPercent - baseline))
            )
        }
        return result()
    }

    private func validatedWindow(_ limits: AccountRateLimits) throws -> RateLimitWindow {
        guard let window = limits.fiveHourWindow,
              window.usedPercent.isFinite, (0...100).contains(window.usedPercent),
              window.resetDate != nil else {
            throw CodexUsageError.fiveHourWindowUnavailable
        }
        return window
    }

    private func sameWindow(_ previous: RateLimitWindow, _ next: RateLimitWindow) -> Bool {
        guard let previousReset = previous.resetDate, let nextReset = next.resetDate else { return false }
        return abs(nextReset.timeIntervalSince(previousReset)) <= 1
            || (previous.usedPercent == 0 && nextReset > previousReset && previousReset > now())
    }

    private func checkOtherAllowance(_ limits: AccountRateLimits) throws {
        if !limits.canUseOrdinaryQuota {
            throw CodexUsageError.otherLimitExhausted
        }
    }
}
