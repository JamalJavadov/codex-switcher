import Foundation
import Testing
@testable import CodexAccountSwitcher

@Test func stateRoundTripKeepsOnlyMetadata() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root)
    let profile = AccountProfile(
        name: "Şəxsi",
        accountLabel: "test@example.com",
        colorHex: "4F7CFF",
        lastKnownPlanType: "plus",
        planStartedAt: Date(timeIntervalSince1970: 1_780_000_000)
    )
    let state = PersistedState(profiles: [profile], activeProfileID: profile.id)

    try store.save(state)

    let loaded = try store.load()
    #expect(loaded.activeProfileID == state.activeProfileID)
    #expect(loaded.profiles.map(\.id) == state.profiles.map(\.id))
    #expect(loaded.profiles.map(\.name) == state.profiles.map(\.name))
    #expect(loaded.profiles[0].lastKnownPlanType == "plus")
    #expect(loaded.profiles[0].planStartedAt == profile.planStartedAt)
    #expect(abs(loaded.profiles[0].createdAt.timeIntervalSince(state.profiles[0].createdAt)) < 0.001)
    let raw = try String(contentsOf: root.appendingPathComponent("state.json"), encoding: .utf8)
    #expect(!raw.contains("access_token"))
    #expect(!raw.contains("refresh_token"))
}

@Test func olderProfileMetadataStillDecodes() throws {
    let json = """
    {
      "profiles": [
        {
          "id": "56E52EB0-0A61-4AC4-8993-0A08A712FBF9",
          "name": "Köhnə profil",
          "accountLabel": "old@example.com",
          "colorHex": "4F7CFF",
          "createdAt": 1780000000000
        }
      ],
      "activeProfileID": null
    }
    """

    let state = try JSONDecoder.codexSwitcher.decode(PersistedState.self, from: Data(json.utf8))

    #expect(state.profiles[0].lastKnownPlanType == nil)
    #expect(state.profiles[0].planStartedAt == nil)
}

@Test func authFileInstallIsAtomicAndPrivate() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = AuthFileManager(codexHome: root)
    let data = Data(#"{"tokens":{"access_token":"test-only","refresh_token":"test-only","id_token":"test-only"}}"#.utf8)

    try manager.install(data)

    #expect(try manager.read() == data)
    let attributes = try FileManager.default.attributesOfItem(atPath: manager.authURL.path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
}

@Test func invalidAuthFileIsRejected() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = AuthFileManager(codexHome: root)

    #expect(throws: AuthFileError.self) {
        try manager.install(Data("not-json".utf8))
    }
}

@Test func rateLimitWindowCalculatesRemainingAndLabel() {
    let fiveHour = RateLimitWindow(usedPercent: 6, windowDurationMins: 300, resetsAt: 1_783_684_630)
    let weekly = RateLimitWindow(usedPercent: 1, windowDurationMins: 10_080, resetsAt: 1_784_271_430)

    #expect(fiveHour.remainingPercent == 94)
    #expect(fiveHour.durationLabel == "5 saat")
    #expect(weekly.remainingPercent == 99)
    #expect(weekly.durationLabel == "1 həftə")
}

@Test func accountPlanNormalizesCodexPlanTypes() {
    #expect(AccountPlan(apiValue: "free") == .free)
    #expect(AccountPlan(apiValue: " PLUS ") == .plus)
    #expect(AccountPlan(apiValue: "Pro") == .pro)
    #expect(AccountPlan(apiValue: "prolite") == .other("Pro Lite"))
    #expect(AccountPlan(apiValue: "business") == .other("Business"))
    #expect(AccountPlan(apiValue: "unknown") == nil)
    #expect(AccountPlan(apiValue: nil) == nil)
}

@Test func accountRateLimitsExposesDisplayPlan() {
    let limits = AccountRateLimits(primary: nil, secondary: nil, planType: "plus", fetchedAt: Date())

    #expect(limits.plan?.displayName == "Plus")
}

@Test func profileTracksSystemAndCurrentPlanDays() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let createdAt = calendar.date(from: DateComponents(year: 2026, month: 7, day: 1, hour: 23))!
    let planChangedAt = calendar.date(from: DateComponents(year: 2026, month: 7, day: 3, hour: 10))!
    let now = calendar.date(from: DateComponents(year: 2026, month: 7, day: 6, hour: 1))!
    var profile = AccountProfile(
        name: "Test",
        accountLabel: "",
        colorHex: "4F7CFF",
        createdAt: createdAt
    )

    profile.recordPlan("plus", observedAt: createdAt)
    #expect(profile.daysInSystem(asOf: now, calendar: calendar) == 5)
    #expect(profile.daysOnCurrentPlan(asOf: now, calendar: calendar) == 5)

    profile.recordPlan("pro", observedAt: planChangedAt)
    #expect(profile.cachedPlan == .pro)
    #expect(profile.planStartedAt == planChangedAt)
    #expect(profile.daysOnCurrentPlan(asOf: now, calendar: calendar) == 3)
}

@MainActor
@Test func profileEditingPersistsWithoutChangingIdentityOrCreationDate() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root)
    let createdAt = Date(timeIntervalSince1970: 1_780_000_000)
    let profile = AccountProfile(
        name: "Əvvəlki ad",
        accountLabel: "old@example.com",
        colorHex: ProfileColor.blue.rawValue,
        createdAt: createdAt
    )
    try store.save(PersistedState(profiles: [profile], activeProfileID: profile.id))
    let model = AppModel(store: store)

    let saved = model.updateProfile(
        profile,
        name: "  Yeni ad  ",
        label: " new@example.com ",
        description: "  İş layihələri üçün hesab  ",
        colorHex: ProfileColor.orange.rawValue
    )
    let reloaded = try store.load().profiles[0]

    #expect(saved)
    #expect(reloaded.id == profile.id)
    #expect(reloaded.createdAt == createdAt)
    #expect(reloaded.name == "Yeni ad")
    #expect(reloaded.accountLabel == "new@example.com")
    #expect(reloaded.profileDescription == "İş layihələri üçün hesab")
    #expect(reloaded.colorHex == ProfileColor.orange.rawValue)
}

@Test func authIdentityUsesStableAccountIDAndJwtEmailWithoutExposingTokens() throws {
    let payload = Data(#"{"email":"person@example.com","sub":"user-subject"}"#.utf8)
        .base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    let token = "e30.\(payload).signature"
    let auth = Data(#"{"auth_mode":"chatgpt","tokens":{"account_id":"account-123","id_token":"\#(token)","access_token":"test","refresh_token":"test"}}"#.utf8)

    let identity = try AuthFileManager().identity(from: auth)

    #expect(identity.stableID == "account-123")
    #expect(identity.email == "person@example.com")
}

@Test func authIdentitiesRequireBothWorkspaceAndUser() {
    let first = CodexAccountIdentity(stableID: "account-1", email: "same@example.com", userID: "user-1")
    let second = CodexAccountIdentity(stableID: "account-2", email: "same@example.com", userID: "user-1")
    let emailOnly = CodexAccountIdentity(stableID: nil, email: "SAME@example.com")

    #expect(!first.matches(second))
    #expect(!first.matches(emailOnly))
    #expect(!first.matches(CodexAccountIdentity(stableID: "account-1", email: "same@example.com", userID: "user-2")))
    #expect(first.matches(CodexAccountIdentity(stableID: "account-1", email: "new@example.com", userID: "user-1")))
}

@Test func usageClientAcceptsSuccessfulProcessCompletion() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let executable = try makeUsageFixture(at: root, script: """
    while [ "$#" -gt 0 ]; do
      if [ "$1" = "--output-last-message" ]; then
        shift
        printf 'Test response' > "$1"
        exit 0
      fi
      shift
    done
    exit 1
    """)

    try await CodexUsageClient().runMeasuredWorkload(
        codexExecutable: executable,
        codexHome: root,
        requestedWordCount: 80
    )
}

@Test func usageClientReportsFailedProcessCompletion() async {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }

    await #expect(throws: CodexUsageError.self) {
        try await CodexUsageClient().runMeasuredWorkload(
            codexExecutable: URL(fileURLWithPath: "/usr/bin/false"),
            codexHome: root,
            requestedWordCount: 80
        )
    }
}

@Test func accountRateLimitsFindsFiveHourWindowInEitherBucket() {
    let fiveHour = RateLimitWindow(usedPercent: 12.4, windowDurationMins: 300, resetsAt: 100)
    let weekly = RateLimitWindow(usedPercent: 25, windowDurationMins: 10_080, resetsAt: 200)

    #expect(AccountRateLimits(primary: fiveHour, secondary: weekly, planType: nil, fetchedAt: Date()).fiveHourWindow == fiveHour)
    #expect(AccountRateLimits(primary: weekly, secondary: fiveHour, planType: nil, fetchedAt: Date()).fiveHourWindow == fiveHour)
}

@Test func usageWorkloadSizingAdaptsWithoutExceedingBounds() {
    #expect(CodexUsageClient.nextWordCount(previousWordCount: 80, observedIncrease: 0, remainingIncrease: 1) == 160)
    #expect(CodexUsageClient.nextWordCount(previousWordCount: 80, observedIncrease: 0.2, remainingIncrease: 0.8) == 240)
    #expect(CodexUsageClient.nextWordCount(previousWordCount: 1_000, observedIncrease: 0, remainingIncrease: 1) == 1_200)
    #expect(CodexUsageClient.nextWordCount(previousWordCount: 80, observedIncrease: 2, remainingIncrease: 0) == 40)
}

@Test func limitConsumptionResultReportsMeasuredTarget() {
    let reached = LimitConsumptionResult(
        beforeUsedPercent: 12.2,
        afterUsedPercent: 13.2,
        requestedIncrease: 1,
        workloadCount: 2
    )
    let partial = LimitConsumptionResult(
        beforeUsedPercent: 12.2,
        afterUsedPercent: 12.8,
        requestedIncrease: 1,
        workloadCount: 6
    )

    #expect(reached.actualIncrease == 1)
    #expect(reached.reachedTarget)
    #expect(!partial.reachedTarget)
}

@MainActor
@Test func previewCredentialsAreCachedForRendering() {

    let model = AppModel(preview: true)
    let profile = try! #require(model.profiles.first)

    #expect(model.hasCredentials(profile))
}

@MainActor
@Test func profilesCanBeReorderedAndPersisted() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root)
    let p1 = AccountProfile(name: "P1", accountLabel: "p1@example.com", colorHex: "4F7CFF")
    let p2 = AccountProfile(name: "P2", accountLabel: "p2@example.com", colorHex: "8B5CF6")
    try store.save(PersistedState(profiles: [p1, p2], activeProfileID: p1.id))
    let model = AppModel(store: store)

    model.moveProfile(withID: p1.id, to: p2.id)

    #expect(model.profiles.map(\.id) == [p2.id, p1.id])
    let reloaded = try store.load()
    #expect(reloaded.profiles.map(\.id) == [p2.id, p1.id])
}
