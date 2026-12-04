import AppKit
import Foundation
import Testing
@testable import CodexAccountSwitcher

@MainActor @Test func copyingEmailUsesFullAddress() {
    let pasteboard = NSPasteboard(name: .init("switcher-tests-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    let email = "very-long-account-label-for-copy-testing@example.com"
    #expect(ProfileClipboard.copy(email, to: pasteboard))
    #expect(pasteboard.string(forType: .string) == email)
}

@MainActor @Test func copyingDescriptionPreservesUnicodeAndNewlines() {
    let pasteboard = NSPasteboard(name: .init("switcher-tests-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    let description = "İş hesabı — Bakı 🇦🇿\n" + String(repeating: "Uzun açıqlama. ", count: 100)
    #expect(ProfileClipboard.copy(description, to: pasteboard))
    #expect(pasteboard.string(forType: .string) == description)
}

@MainActor @Test func emptyCopyDoesNotClearExistingClipboard() {
    let pasteboard = NSPasteboard(name: .init("switcher-tests-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    #expect(ProfileClipboard.copy("Existing text", to: pasteboard))
    #expect(!ProfileClipboard.copy(" \n ", to: pasteboard))
    #expect(pasteboard.string(forType: .string) == "Existing text")
}

@MainActor @Test func descriptionCanBeAddedEditedAndRemovedWithoutChangingAccount() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root)
    let profile = AccountProfile(name: "Test", accountLabel: "test@example.com", colorHex: ProfileColor.blue.rawValue)
    try store.save(PersistedState(profiles: [profile], activeProfileID: profile.id))
    let model = AppModel(store: store)

    for description in ["İlk açıqlama", "Yeni açıqlama\nİkinci sətir", "  "] {
        #expect(model.updateProfile(profile, name: profile.name, label: profile.accountLabel,
                                    description: description, colorHex: profile.colorHex))
        let state = try store.load()
        let saved = try #require(state.profiles.first)
        #expect(saved.profileDescription == (description == "  " ? nil : description))
        #expect(saved.id == profile.id)
        #expect(saved.accountLabel == profile.accountLabel)
        #expect(state.activeProfileID == profile.id)
    }
}

@MainActor @Test func previewLeavesLiveTemporaryDirectoriesUntouched() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ProfileStore(rootURL: root)
    let usage = store.usageDirectory(for: UUID())
    try FileManager.default.createDirectory(at: usage, withIntermediateDirectories: true)
    let model = AppModel(store: store, preview: true)
    #expect(model.isPreviewMode)
    #expect(FileManager.default.fileExists(atPath: usage.path))
}
