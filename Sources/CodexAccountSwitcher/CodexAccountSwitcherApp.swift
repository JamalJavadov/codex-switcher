import SwiftUI

@main
enum SwitcherEntry {
    static func main() {
        let arguments = CommandLine.arguments.dropFirst()
        if arguments.first == "--compare-profiles" {
            ProfileComparison.run(Array(arguments.dropFirst()))
        } else {
            CodexAccountSwitcherApp.main()
        }
    }
}

struct CodexAccountSwitcherApp: App {
    @NSApplicationDelegateAdaptor(SwitcherLifecycle.self) private var lifecycle
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 780, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 920, height: 640)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("Codex Account Switcher haqqında") {
                    AppBrand.showAboutPanel()
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Hesab əlavə et…") {
                    model.isAddSheetPresented = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!model.canMutateAccounts)
            }
        }
    }
}

final class SwitcherLifecycle: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
