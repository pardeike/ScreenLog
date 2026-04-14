import SwiftUI

struct MenuBarMenuView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let lastErrorMessage {
                Text(lastErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(model.canStopRecording ? "Stop Recording" : "Start Recording") {
                model.beginToggleRecording()
            }

            Divider()

            if model.captureTargetMode == .region {
                Button("Select Rectangle...") {
                    model.beginSelectRectangle()
                }
            }

            if !model.hasScreenRecordingPermission {
                Button("Grant Screen Recording Permission") {
                    model.requestScreenRecordingPermission()
                }
            }

            Button("Settings...") {
                model.showSettingsWindow()
            }

            if model.lastRecordingURL != nil {
                Button("Reveal Last Recording") {
                    model.revealLastRecording()
                }
            }

            Divider()

            Button("Quit ScreenLog") {
                NSApp.terminate(nil)
            }
        }
        .padding(10)
        .frame(width: 320, alignment: .leading)
    }

    private var lastErrorMessage: String? {
        model.lastErrorMessage
    }
}
