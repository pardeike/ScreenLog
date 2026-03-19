import SwiftUI

struct MenuBarMenuView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.isRecording ? "Recording" : model.recorderStateDescription)
                .font(.headline)

            Text(model.captureTargetSummary)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let automationMatchDescription, model.preferences.automation.isEnabled {
                Text("Automation: \(automationMatchDescription)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let lastErrorMessage {
                Text(lastErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            Button(model.isRecording ? "Stop Recording" : "Start Recording") {
                model.beginToggleRecording()
            }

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

            Button("Refresh Windows") {
                model.beginRefreshShareableContent()
            }

            Button("Open Settings...") {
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

    private var automationMatchDescription: String? {
        model.automationMatchDescription
    }
}

