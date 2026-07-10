import SwiftUI

@main
struct CodexAccountSwitcherApp: App {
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
            CommandGroup(replacing: .newItem) {
                Button("Hesab əlavə et…") {
                    model.isAddSheetPresented = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(model.profiles.count >= AppModel.maximumProfiles || model.isBusy)
            }
        }
    }
}
