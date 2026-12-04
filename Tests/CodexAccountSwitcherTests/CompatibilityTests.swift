import Foundation
import Testing
@testable import CodexAccountSwitcher

@Test func nullableResetPreservesBothWindows() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let server = try makeUsageFixture(at: home, script: #"""
    read -r request
    printf '%s\n' '{"id":0,"result":{}}'
    read -r initialized
    read -r request
    printf '%s\n' '{"id":1,"result":{"accountId":"workspace-a","ordinaryUsageAllowed":false,"rateLimits":{"primary":{"usedPercent":5,"resetsAt":null,"windowDurationMins":300},"secondary":{"usedPercent":22,"resetsAt":1800000000,"windowDurationMins":10080}}}}'
    """#)
    let limits = try await RateLimitClient().fetch(codexExecutable: server, codexHome: home, expectedWorkspace: "workspace-a")
    #expect(limits.primary?.usedPercent == 5)
    #expect(limits.primary?.resetDate == nil)
    #expect(limits.secondary?.usedPercent == 22)
    #expect(limits.ordinaryUsageAllowed == false)
    await #expect(throws: RateLimitError.wrongAccount) {
        try await RateLimitClient().fetch(codexExecutable: server, codexHome: home, expectedWorkspace: "workspace-b")
    }
}

@Test func rateLimitTimeoutStopsProcessIgnoringTermination() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let server = try makeUsageFixture(at: home, script: "trap '' TERM\nwhile :; do :; done")
    let start = ContinuousClock.now
    await #expect(throws: RateLimitError.timeout) {
        try await RateLimitClient(timeout: .milliseconds(120)).fetch(codexExecutable: server, codexHome: home)
    }
    #expect(start.duration(to: .now) < .seconds(2))
}

@Test func profilesSharingWorkspaceAreOnlyChargedOncePerBatch() {
    let a = AccountProfile(name: "A", accountLabel: "", colorHex: "")
    let b = AccountProfile(name: "B", accountLabel: "", colorHex: "")
    let c = AccountProfile(name: "C", accountLabel: "", colorHex: "")
    let d = AccountProfile(name: "D", accountLabel: "", colorHex: "")
    let groups = ProfileGroups(identities: [
        a.id: .init(stableID: "workspace-1", email: nil, userID: "user-1"),
        b.id: .init(stableID: "workspace-1", email: nil, userID: "user-1"),
        c.id: .init(stableID: "workspace-1", email: nil, userID: "user-2"),
        d.id: .init(stableID: "workspace-2", email: nil, userID: "user-1")
    ])
    #expect(groups.duplicates(of: b.id) == Set([a.id, b.id]))
    #expect(groups.sharedWorkspaceCount(for: a.id) == 2)
    #expect(groups.usageTargets([a, b, c, d], active: b.id).map(\.id) == [b.id, d.id])
}

private final class MemoryCredentials: ProfileCredentials {
    var entries: [UUID: Data] = [:]
    func save(_ data: Data, for profileID: UUID) throws { entries[profileID] = data }
    func load(for profileID: UUID) throws -> Data? { entries[profileID] }
    func delete(for profileID: UUID) throws { entries[profileID] = nil }
}

@MainActor
private final class SimulatedDesktop: CodexDesktop {
    var isRunning = false
    var openingFails = false
    var hasOtherWriters = false
    var quitCount = 0
    var executableURL = URL(fileURLWithPath: "/dev/null")
    func desktop() throws -> URL { URL(fileURLWithPath: "/dev/null") }
    func executable() throws -> URL { executableURL }
    func requireNoOtherWriters() throws {
        if hasOtherWriters { throw CodexManagerError.otherCodexRunning }
    }
    func quit() async throws { quitCount += 1; isRunning = false; try requireNoOtherWriters() }
    func open(_ app: URL, codexHome: URL) async throws {
        if openingFails { throw CocoaError(.fileNoSuchFile) }
        isRunning = true
    }
}

private func syntheticAuth(workspace: String, user: String, revision: Int) -> Data {
    let claims = Data(#"{"sub":"\#(user)"}"#.utf8).base64EncodedString()
    return Data(#"{"auth_mode":"chatgpt","last_refresh":"2026-11-08T00:00:0\#(revision)Z","tokens":{"account_id":"\#(workspace)","id_token":"test.\#(claims).test","access_token":"test","refresh_token":"test"}}"#.utf8)
}

@MainActor @Test func applicationCanSynchronizeAndSaveAnEleventhProfile() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root.appendingPathComponent("profiles"))
    let files = AuthFileManager(codexHome: root.appendingPathComponent("active"))
    let credentials = MemoryCredentials()
    let profiles = (1...10).map { index in
        let profile = AccountProfile(name: "Profile \(index)", accountLabel: "", colorHex: ProfileColor.blue.rawValue)
        credentials.entries[profile.id] = syntheticAuth(workspace: "workspace-\(index)", user: "user-\(index)", revision: 1)
        return profile
    }
    try store.save(PersistedState(profiles: profiles))
    let auth = syntheticAuth(workspace: "workspace-11", user: "user-11", revision: 1)
    try files.install(auth)
    let model = AppModel(
        store: store,
        codex: CodexManager(keychain: credentials, authFiles: files, profileStore: store, installation: SimulatedDesktop()),
        preview: false
    )

    model.synchronizeCurrentAccount()
    #expect(model.isAddSheetPresented)
    #expect(model.isAddingDetectedCurrentAccount)
    model.addCurrentAccount(name: "Profile 11", label: "", description: "", colorHex: ProfileColor.blue.rawValue)

    let saved = try store.load()
    let added = try #require(saved.profiles.last)
    #expect(saved.profiles.count == 11)
    #expect(saved.profiles.dropLast().map(\.id) == profiles.map(\.id))
    #expect(added.name == "Profile 11")
    #expect(saved.activeProfileID == added.id)
    #expect(credentials.entries[added.id] == auth)
}

@MainActor @Test func fullQuotaIsReadInBackgroundAndConsumedOnlyOnManualRequest() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let reset = Int(Date().timeIntervalSince1970) + 18_000
    let script = #"""
    if [ "$1" = exec ]; then
        while [ "$1" != --output-last-message ]; do shift; done
        printf 'completed\n' > "$2"
        printf 'exec\n' >> "\#(root.path)/workloads"
    else
        read -r request
        printf '%s\n' '{"id":0,"result":{}}'
        read -r initialized
        read -r request
        if [ -f "\#(root.path)/workloads" ]; then
            percent=1
        else
            percent=0
        fi
        printf '{"id":1,"result":{"accountId":"workspace-a","rateLimits":{"primary":{"usedPercent":%s,"windowDurationMins":300,"resetsAt":%s}}}}\n' "$percent" "\#(reset)"
    fi
    """#
    let desktop = SimulatedDesktop()
    desktop.executableURL = try makeUsageFixture(at: root, script: script)
    let credentials = MemoryCredentials()
    let profile = AccountProfile(name: "Test", accountLabel: "", colorHex: ProfileColor.blue.rawValue)
    let auth = syntheticAuth(workspace: "workspace-a", user: "user-a", revision: 1)
    credentials.entries[profile.id] = auth
    let files = AuthFileManager(codexHome: root.appendingPathComponent("active"))
    try files.install(auth)
    let store = ProfileStore(rootURL: root)
    try store.save(PersistedState(profiles: [profile], activeProfileID: profile.id))
    let model = AppModel(
        store: store, codex: CodexManager(keychain: credentials, authFiles: files, profileStore: store, installation: desktop),
        preview: false
    )
    let firstReadDeadline = ContinuousClock.now.advanced(by: .seconds(5))
    while model.usageState(for: profile) == nil, ContinuousClock.now < firstReadDeadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    guard case .loaded(let firstLimits) = model.usageState(for: profile) else {
        Issue.record("Background quota read did not complete.")
        return
    }
    #expect(firstLimits.fiveHourWindow?.usedPercent == 0)
    let workloadLog = root.appendingPathComponent("workloads")
    try await Task.sleep(for: .milliseconds(350))
    #expect(!FileManager.default.fileExists(atPath: workloadLog.path))

    model.useOnePercent(onlyActive: true)
    let manualDeadline = ContinuousClock.now.advanced(by: .seconds(10))
    while model.isStartingAllLimits || model.usageState(for: profile) == .loading,
          ContinuousClock.now < manualDeadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(!model.isStartingAllLimits)
    #expect(try String(contentsOf: workloadLog, encoding: .utf8) == "exec\n")
    guard case .loaded(let finalLimits) = model.usageState(for: profile) else {
        Issue.record("Manual quota update did not complete.")
        return
    }
    #expect(finalLimits.fiveHourWindow?.usedPercent == 1)
    #expect(try files.read() == auth)
    let remainingHomes = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Usage").path)
    #expect(remainingHomes.isEmpty)
}

@MainActor @Test func externalAccountChangePreservesTheCorrectProfileAndRollsBackFailedOpen() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let files = AuthFileManager(codexHome: home)
    let a = UUID()
    let b = UUID()
    let c = UUID()
    let aData = syntheticAuth(workspace: "a", user: "a", revision: 1)
    let bData = syntheticAuth(workspace: "b", user: "b", revision: 1)
    let current = syntheticAuth(workspace: "b", user: "b", revision: 2)
    let cData = syntheticAuth(workspace: "c", user: "c", revision: 1)
    let credentials = MemoryCredentials()
    credentials.entries = [a: aData, b: bData, c: cData]
    let identities = try credentials.entries.mapValues(files.verifiedIdentity)
    try files.install(current)
    let desktop = SimulatedDesktop()
    desktop.openingFails = true
    let manager = CodexManager(keychain: credentials, authFiles: files, installation: desktop)
    await #expect(throws: CocoaError.self) { try await manager.activate(profileID: c, known: identities) }
    #expect(try files.read() == current)
    #expect(credentials.entries[a] == aData)
    #expect(credentials.entries[b] == current)

    desktop.openingFails = false
    try await manager.activate(profileID: c, known: identities)
    #expect(try files.read() == cData)
    await #expect(throws: AuthFileError.identityMismatch) {
        try await manager.renew(profileID: a, with: bData, known: identities)
    }
    #expect(credentials.entries[a] == aData)
}

@MainActor @Test func duplicateRepairRequiresExpectedEmailAndLeavesActiveFileIntact() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let auth = AuthFileManager(codexHome: home)
    let first = UUID()
    let second = UUID()
    let original = syntheticAuth(workspace: "shared", user: "user", revision: 1)
    let claims = Data(#"{"sub":"new-user","email":"new@example.com"}"#.utf8).base64EncodedString()
    let replacement = Data(#"{"auth_mode":"chatgpt","tokens":{"account_id":"new-workspace","id_token":"test.\#(claims).test","access_token":"test","refresh_token":"test"}}"#.utf8)
    let credentials = MemoryCredentials()
    credentials.entries = [first: original, second: original]
    let known = try credentials.entries.mapValues(auth.verifiedIdentity)
    try auth.install(original)
    let manager = CodexManager(keychain: credentials, authFiles: auth, installation: SimulatedDesktop())
    #expect(throws: CodexManagerError.self) {
        try manager.repairDuplicate(profileID: second, expectedEmail: "different@example.com", with: replacement, known: known)
    }
    #expect(credentials.entries[second] == original)
    try manager.repairDuplicate(profileID: second, expectedEmail: "new@example.com", with: replacement, known: known)
    #expect(credentials.entries[first] == original)
    #expect(credentials.entries[second] == replacement)
    #expect(try auth.read() == original)
}
