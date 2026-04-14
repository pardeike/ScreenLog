import SwiftUI

@main
struct ScreenLogApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra(isInserted: menuBarExtraVisibility) {
            MenuBarMenuView()
                .environment(model)
        } label: {
            Label("ScreenLog", systemImage: model.isRecording ? "record.circle.fill" : "record.circle")
        }
        .menuBarExtraStyle(.menu)
    }

    private var menuBarExtraVisibility: Binding<Bool> {
        Binding(
            get: { model.isMenuBarExtraVisible },
            set: { _ in }
        )
    }
}
