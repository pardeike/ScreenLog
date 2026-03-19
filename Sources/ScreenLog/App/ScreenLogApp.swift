import SwiftUI

@main
struct ScreenLogApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarMenuView()
                .environment(model)
        } label: {
            Label("ScreenLog", systemImage: model.isRecording ? "record.circle.fill" : "record.circle")
        }
        .menuBarExtraStyle(.menu)
    }
}
