import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            permissionsSection
            captureSection
            outputSection
            recordingOptionsSection
            shortcutSection
            automationSection
        }
        .formStyle(.grouped)
        .padding()
    }

    private var permissionsSection: some View {
        Section("Permissions") {
            HStack {
                Text(model.hasScreenRecordingPermission ? "Screen Recording permission granted." : "Screen Recording permission not granted.")
                Spacer()
                Button(model.hasScreenRecordingPermission ? "Refresh Windows" : "Grant Access") {
                    if model.hasScreenRecordingPermission {
                        model.beginRefreshShareableContent()
                    } else {
                        model.requestScreenRecordingPermission()
                    }
                }
            }

            if !model.shareableContentMessage.isEmpty {
                Text(model.shareableContentMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var captureSection: some View {
        Section("Capture Target") {
            Picker("Mode", selection: targetModeBinding) {
                ForEach(CaptureTargetMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            switch model.captureTargetMode {
            case .display:
                displayTargetPicker
            case .window:
                windowTargetPicker
            case .application:
                applicationTargetPicker
            case .region:
                regionTargetPicker
            }

            Text(model.captureTargetSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var outputSection: some View {
        Section("Output") {
            Text(model.preferences.outputDirectory)
                .textSelection(.enabled)
                .font(.caption)

            HStack {
                Button("Choose Folder...") {
                    model.chooseOutputDirectory()
                }

                Button("Open Folder") {
                    model.revealOutputDirectory()
                }
            }
        }
    }

    private var recordingOptionsSection: some View {
        Section("Recording Options") {
            Toggle("Include cursor", isOn: includeCursorBinding)
            Toggle("Highlight mouse clicks", isOn: showMouseClicksBinding)
            Toggle("Capture system audio", isOn: captureSystemAudioBinding)
            Toggle("Capture microphone", isOn: captureMicrophoneBinding)

            Stepper(value: maxFPSBinding, in: 15 ... 60, step: 5) {
                Text("Max FPS: \(model.preferences.maxFramesPerSecond)")
            }
        }
    }

    private var shortcutSection: some View {
        Section("Shortcuts") {
            ShortcutRecorder(
                title: "Toggle recording",
                shortcut: model.preferences.toggleRecordingShortcut
            ) { shortcut in
                model.updateShortcut(shortcut, for: .toggleRecording)
            }

            ShortcutRecorder(
                title: "Start recording",
                shortcut: model.preferences.startRecordingShortcut
            ) { shortcut in
                model.updateShortcut(shortcut, for: .startRecording)
            }

            ShortcutRecorder(
                title: "Stop recording",
                shortcut: model.preferences.stopRecordingShortcut
            ) { shortcut in
                model.updateShortcut(shortcut, for: .stopRecording)
            }

            ShortcutRecorder(
                title: "Show settings",
                shortcut: model.preferences.showSettingsShortcut
            ) { shortcut in
                model.updateShortcut(shortcut, for: .showSettings)
            }
        }
    }

    private var automationSection: some View {
        Section("Automation") {
            Toggle("Enable window trigger", isOn: automationEnabledBinding)

            TextField("Bundle identifier, for example com.apple.Safari", text: automationBundleIdentifierBinding)
            TextField("Window title contains", text: automationTitleContainsBinding)

            Picker("When a match appears", selection: automationActionBinding) {
                ForEach(WindowAutomationRule.Action.allCases) { action in
                    Text(action.title).tag(action)
                }
            }

            Toggle("Stop when the window disappears", isOn: automationStopWhenWindowDisappearsBinding)

            if let automationMatchDescription = model.automationMatchDescription {
                Text("Current match: \(automationMatchDescription)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var displayTargetPicker: some View {
        Picker("Display", selection: displayTargetBinding) {
            ForEach(model.availableDisplays) { display in
                Text("\(display.name) (\(display.subtitle))").tag(display.id)
            }
        }
    }

    private var windowTargetPicker: some View {
        Group {
            if model.availableWindows.isEmpty {
                Text("No shareable windows are currently available.")
                    .foregroundStyle(.secondary)
                Button("Refresh Windows") {
                    model.beginRefreshShareableContent()
                }
            } else {
                Picker("Window", selection: windowTargetBinding) {
                    ForEach(model.availableWindows) { window in
                        Text(window.displayName).tag(window.id)
                    }
                }
            }
        }
    }

    private var applicationTargetPicker: some View {
        Group {
            Picker("Application", selection: applicationTargetBinding) {
                ForEach(model.availableApplications) { application in
                    Text(application.name).tag(application.bundleIdentifier)
                }
            }

            Picker("Display", selection: applicationDisplayTargetBinding) {
                ForEach(model.availableDisplays) { display in
                    Text("\(display.name) (\(display.subtitle))").tag(display.id)
                }
            }
        }
    }

    private var regionTargetPicker: some View {
        Group {
            Picker("Display", selection: regionTargetDisplayBinding) {
                ForEach(model.availableDisplays) { display in
                    Text("\(display.name) (\(display.subtitle))").tag(display.id)
                }
            }

            HStack {
                Text(model.regionDescription)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Select Rectangle...") {
                    model.beginSelectRectangle()
                }
            }
        }
    }

    private var targetModeBinding: Binding<CaptureTargetMode> {
        Binding(
            get: { model.captureTargetMode },
            set: { model.setCaptureTargetMode($0) }
        )
    }

    private var displayTargetBinding: Binding<UInt32> {
        Binding(
            get: { model.displayTargetSelectionID },
            set: { model.setDisplayTarget(displayID: $0) }
        )
    }

    private var windowTargetBinding: Binding<UInt32> {
        Binding(
            get: { model.windowTargetSelectionID },
            set: { model.setWindowTarget(windowID: $0) }
        )
    }

    private var applicationTargetBinding: Binding<String> {
        Binding(
            get: { model.applicationTargetSelectionID },
            set: { model.setApplicationTarget(bundleIdentifier: $0) }
        )
    }

    private var applicationDisplayTargetBinding: Binding<UInt32> {
        Binding(
            get: { model.applicationTargetDisplaySelectionID },
            set: { model.setApplicationTargetDisplay(displayID: $0) }
        )
    }

    private var regionTargetDisplayBinding: Binding<UInt32> {
        Binding(
            get: { model.regionTargetDisplaySelectionID },
            set: { model.setRegionTargetDisplay(displayID: $0) }
        )
    }

    private var includeCursorBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.includeCursor },
            set: { model.preferences.includeCursor = $0 }
        )
    }

    private var showMouseClicksBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.showMouseClicks },
            set: { model.preferences.showMouseClicks = $0 }
        )
    }

    private var captureSystemAudioBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.captureSystemAudio },
            set: { model.preferences.captureSystemAudio = $0 }
        )
    }

    private var captureMicrophoneBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.captureMicrophone },
            set: { model.preferences.captureMicrophone = $0 }
        )
    }

    private var maxFPSBinding: Binding<Int> {
        Binding(
            get: { model.preferences.maxFramesPerSecond },
            set: { model.preferences.maxFramesPerSecond = $0 }
        )
    }

    private var automationEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.automation.isEnabled },
            set: { model.preferences.automation.isEnabled = $0 }
        )
    }

    private var automationBundleIdentifierBinding: Binding<String> {
        Binding(
            get: { model.preferences.automation.bundleIdentifier },
            set: { model.preferences.automation.bundleIdentifier = $0 }
        )
    }

    private var automationTitleContainsBinding: Binding<String> {
        Binding(
            get: { model.preferences.automation.titleContains },
            set: { model.preferences.automation.titleContains = $0 }
        )
    }

    private var automationActionBinding: Binding<WindowAutomationRule.Action> {
        Binding(
            get: { model.preferences.automation.startAction },
            set: { model.preferences.automation.startAction = $0 }
        )
    }

    private var automationStopWhenWindowDisappearsBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.automation.stopWhenWindowDisappears },
            set: { model.preferences.automation.stopWhenWindowDisappears = $0 }
        )
    }
}

