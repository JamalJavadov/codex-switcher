import Foundation
import Testing
@testable import CodexAccountSwitcher

@Test func stateRoundTripKeepsOnlyMetadata() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root)
    let profile = AccountProfile(name: "Şəxsi", accountLabel: "test@example.com", colorHex: "4F7CFF")
    let state = PersistedState(profiles: [profile], activeProfileID: profile.id)

    try store.save(state)

    let loaded = try store.load()
    #expect(loaded.activeProfileID == state.activeProfileID)
    #expect(loaded.profiles.map(\.id) == state.profiles.map(\.id))
    #expect(loaded.profiles.map(\.name) == state.profiles.map(\.name))
    #expect(abs(loaded.profiles[0].createdAt.timeIntervalSince(state.profiles[0].createdAt)) < 0.001)
    let raw = try String(contentsOf: root.appendingPathComponent("state.json"), encoding: .utf8)
    #expect(!raw.contains("access_token"))
    #expect(!raw.contains("refresh_token"))
}

@Test func authFileInstallIsAtomicAndPrivate() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let manager = AuthFileManager(codexHome: root)
    let data = Data(#"{"tokens":{"access_token":"test-only"}}"#.utf8)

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

@MainActor
@Test func applicationAllowsTenProfiles() {
    #expect(AppModel.maximumProfiles == 10)
}

@MainActor
@Test func previewCredentialsAreCachedForRendering() {
    setenv("CODEX_SWITCHER_PREVIEW_DATA", "1", 1)
    defer { unsetenv("CODEX_SWITCHER_PREVIEW_DATA") }

    let model = AppModel()
    let profile = try! #require(model.profiles.first)

    #expect(model.hasCredentials(profile))
}
