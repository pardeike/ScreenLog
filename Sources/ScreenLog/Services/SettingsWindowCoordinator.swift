import AppKit
import SwiftUI

@MainActor
final class SettingsWindowCoordinator {
    private var controller: NSWindowController?

    func show(model: AppModel) {
        if controller == nil {
            controller = makeController(model: model)
        }

        controller?.showWindow(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeController(model: AppModel) -> NSWindowController {
        let hostingController = NSHostingController(rootView: AnyView(SettingsView().environment(model)))
        let window = NSWindow(contentViewController: hostingController)
        window.title = "ScreenLog Settings"
        window.setContentSize(NSSize(width: 920, height: 780))
        window.minSize = NSSize(width: 880, height: 720)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unifiedCompact
        window.center()
        window.isReleasedWhenClosed = false
        return NSWindowController(window: window)
    }
}
