import Foundation
import Testing
@testable import CodexAccountSwitcher

func makeUsageFixture(at root: URL, script: String) throws -> URL {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let url = root.appendingPathComponent("fake-codex")
    try Data(("#!/bin/sh\n" + script + "\n").utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    return url
}

@MainActor
private final class UsageFixture {
    var values: [Double]
    var words: [Int] = []
    var weekly: Double = 20
    var reset: Double = Date().addingTimeInterval(10_000).timeIntervalSince1970
    var polls = 0
    init(_ values: [Double]) { self.values = values }
    func fetch() -> AccountRateLimits {
        polls += 1
        let value = values.count > 1 ? values.removeFirst() : values[0]
        return AccountRateLimits(
            primary: RateLimitWindow(usedPercent: value, windowDurationMins: 300, resetsAt: reset),
            secondary: RateLimitWindow(usedPercent: weekly, windowDurationMins: 10_080, resetsAt: reset),
            planType: "plus", fetchedAt: Date()
        )
    }
    func run(_ runner: LimitConsumptionRunner = LimitConsumptionRunner()) async throws -> LimitConsumptionResult {
        try await runner.run(fetch: { self.fetch() }, work: { self.words.append($0) }, pause: { _ in })
    }
}

@MainActor @Test func continuesBeyondSixWorkloadsUntilMeasuredTarget() async throws {
    let fixture = UsageFixture(Array(repeating: 0, count: 22) + [1])
    let result = try await fixture.run()
    #expect(result.reachedTarget)
    #expect(result.workloadCount == 8)
    #expect(fixture.words.count == 8)
}

@MainActor @Test func delayedAccountingDoesNotTriggerAnotherWorkload() async throws {
    let fixture = UsageFixture([0, 0, 0, 1])
    let result = try await fixture.run()
    #expect(result.reachedTarget)
    #expect(fixture.words.count == 1)
}

@MainActor @Test func adaptsUsingLastWorkloadDeltaNotCumulativeDelta() async throws {
    let fixture = UsageFixture([10, 10.2, 10.2, 10.2, 10.4, 10.4, 10.4, 11])
    _ = try await fixture.run()
    #expect(fixture.words == [160, 480, 1_080])
}

@MainActor @Test func safetyCapReturnsIncompleteNotSuccess() async throws {
    let fixture = UsageFixture([0])
    let result = try await fixture.run(LimitConsumptionRunner(maximumWorkloads: 3))
    #expect(!result.reachedTarget)
    #expect(result.actualIncrease == 0)
    #expect(fixture.words.count == 3)
}

@MainActor @Test func weeklyExhaustionSendsNoWork() async {
    let fixture = UsageFixture([0])
    fixture.weekly = 100
    await #expect(throws: CodexUsageError.self) { try await fixture.run() }
    #expect(fixture.words.isEmpty)
}

@MainActor @Test func insufficientAllowanceSendsNoWork() async {
    let fixture = UsageFixture([99.5])
    await #expect(throws: CodexUsageError.self) { try await fixture.run() }
    #expect(fixture.words.isEmpty)
}

@MainActor @Test func resetOrRegressingCounterStopsRatherThanBurningNewWindow() async {
    let fixture = UsageFixture([20, 0])
    await #expect(throws: CodexUsageError.self) { try await fixture.run() }
    #expect(fixture.words.count == 1)
}

@MainActor @Test func measurementFailureDoesNotSubmitBlindRetries() async {
    var polls = 0
    var work = 0
    let fixture = UsageFixture([0])
    await #expect(throws: RateLimitError.self) {
        try await LimitConsumptionRunner().run(fetch: {
            polls += 1
            if polls > 1 { throw RateLimitError.timeout }
            return fixture.fetch()
        }, work: { _ in work += 1 }, pause: { _ in })
    }
    #expect(work == 1)
}

@MainActor @Test func stopRequestSendsNoWork() async {
    let fixture = UsageFixture([0])
    await #expect(throws: CancellationError.self) {
        try await LimitConsumptionRunner().run(fetch: { fixture.fetch() }, work: { fixture.words.append($0) },
                                             pause: { _ in }, shouldStop: { true })
    }
    #expect(fixture.words.isEmpty)
}

@Test func zeroExitWithoutResponseIsNotSuccessfulWork() async {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    await #expect(throws: CodexUsageError.self) {
        try await CodexUsageClient().runMeasuredWorkload(codexExecutable: URL(fileURLWithPath: "/usr/bin/true"), codexHome: root, requestedWordCount: 80)
    }
}

@Test func workloadTimeoutTerminatesChild() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = try makeUsageFixture(at: root, script: "exec /bin/sleep 10")
    let start = Date()
    await #expect(throws: CodexUsageError.self) {
        try await CodexUsageClient(timeoutSeconds: 0.1).runMeasuredWorkload(codexExecutable: executable, codexHome: root, requestedWordCount: 80)
    }
    #expect(Date().timeIntervalSince(start) < 5)
}

@Test func belowOnePercentIsNeverMarkedReached() {
    #expect(!LimitConsumptionResult(beforeUsedPercent: 0, afterUsedPercent: 0.995,
                                   requestedIncrease: 1, workloadCount: 1).reachedTarget)
}

@MainActor @Test func productionContinuesBeyondOldRequestCap() async throws {
    let fixture = UsageFixture(Array(repeating: 0, count: 76) + [1])
    let result = try await fixture.run()
    #expect(result.reachedTarget)
    #expect(result.workloadCount == 26)
}

@MainActor @Test func productionContinuesBeyondOldDurationCap() async throws {
    let fixture = UsageFixture([0, 0, 0, 0, 1])
    var time = Date()
    let runner = LimitConsumptionRunner(now: { time })
    let result = try await runner.run(fetch: { fixture.fetch() }, work: { fixture.words.append($0) },
                                      pause: { _ in time = time.addingTimeInterval(400) })
    #expect(result.reachedTarget)
    #expect(result.workloadCount == 2)
}

@MainActor @Test func lastAvailablePercentagePointCanBeConsumed() async throws {
    let fixture = UsageFixture([99, 100])
    let result = try await fixture.run()
    #expect(result.reachedTarget)
    #expect(result.actualIncrease == 1)
    #expect(fixture.words.count == 1)
}

@MainActor @Test func noWorkIsSubmittedAfterTargetIsMeasured() async throws {
    let fixture = UsageFixture([30, 31, 32])
    let result = try await fixture.run()
    #expect(result.reachedTarget)
    #expect(fixture.words.count == 1)
    #expect(fixture.polls == 2)
}
