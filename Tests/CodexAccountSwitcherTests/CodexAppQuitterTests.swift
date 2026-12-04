import Foundation
import Testing
@testable import CodexAccountSwitcher

@MainActor
private final class FakeCodexApplication: QuitManagedApplication {
    var isRunning = true
    var exitsGracefully = false
    var terminateCount = 0

    func terminate() -> Bool {
        terminateCount += 1
        if exitsGracefully { isRunning = false }
        return true
    }
}

@MainActor
@Test func accountSwitchWaitsForGracefulQuit() async throws {
    let app = FakeCodexApplication()
    app.exitsGracefully = true
    let quitter = CodexAppQuitter(
        runningApplications: { app.isRunning ? [app] : [] },
        pause: {}
    )

    try await quitter.quit()

    #expect(!app.isRunning)
    #expect(app.terminateCount == 1)
}

@MainActor
@Test func accountSwitchNeverProceedsWhileCodexRemainsOpen() async {
    let app = FakeCodexApplication()
    let quitter = CodexAppQuitter(
        runningApplications: { app.isRunning ? [app] : [] },
        pause: {}
    )

    await #expect(throws: CodexManagerError.self) {
        try await quitter.quit()
    }
    #expect(app.isRunning)
    #expect(app.terminateCount == 1)
}

@Test func codexProcessScanSkipsOwnHelpersAndUnrelatedProcesses() {
    let ps = """
      101     1 S    /Applications/ChatGPT.app/Contents/Resources/codex
      102   500 S+   /opt/homebrew/bin/codex
      103   999 S    /Users/me/.codex/usage/codex
      104     1 Z    codex
      105     1 S    /Applications/ChatGPT.app/Contents/MacOS/ChatGPT
      106     1 S    /Users/me/.codex/plugins/ChatGPT for Chrome
      107     1 S    /usr/local/bin/codex-aarch64-apple-darwin
    """
    #expect(CodexInstallation.parseCodexProcessIDs(ps, ownPID: 999) == [101, 102, 107])
}
