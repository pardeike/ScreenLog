import AppKit
import Carbon
import SwiftUI

struct ShortcutRecorder: View {
    let title: String
    let shortcut: HotKeyShortcut?
    let onChange: (HotKeyShortcut?) -> Void

    @State private var isCapturing = false
    @State private var eventMonitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(isCapturing ? "Press shortcut..." : shortcut?.displayString ?? "Not Set") {
                beginCapture()
            }
            .frame(minWidth: 150, alignment: .leading)

            Button("Clear") {
                endCapture()
                onChange(nil)
            }
            .disabled(shortcut == nil && !isCapturing)
        }
        .onDisappear {
            endCapture()
        }
    }

    private func beginCapture() {
        guard !isCapturing else {
            return
        }

        isCapturing = true
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                endCapture()
                return nil
            }

            guard let capturedShortcut = HotKeyShortcut.from(event: event) else {
                return nil
            }

            onChange(capturedShortcut)
            endCapture()
            return nil
        }
    }

    private func endCapture() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }

        isCapturing = false
    }
}

