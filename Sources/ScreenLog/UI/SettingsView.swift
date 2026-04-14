import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            captureSection
            outputSection
            recordingOptionsSection
            shortcutSection
            automationSection
        }
        .formStyle(.grouped)
        .padding()
    }

    private var captureSection: some View {
        Section("Capture Target") {
            if !model.hasScreenRecordingPermission {
                capturePermissionNotice
            } else if !model.shareableContentMessage.isEmpty {
                captureTargetErrorNotice
            }

            if model.captureTargetMode == .region {
                regionTargetPicker
            } else {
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
                    EmptyView()
                }

                Text(model.captureTargetSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var capturePermissionNotice: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                Text("Screen Recording access is required for live window, app, and rectangle previews.")
                    .font(.callout)

                Text(model.shareableContentMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Grant Access") {
                model.requestScreenRecordingPermission()
            }
        }
        .padding(.vertical, 2)
    }

    private var captureTargetErrorNotice: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.secondary)
                .padding(.top, 1)

            Text(model.shareableContentMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            refreshTargetsButton
        }
        .padding(.vertical, 2)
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

            Picker("Video size", selection: captureResolutionModeBinding) {
                ForEach(CaptureResolutionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            if model.preferences.captureResolutionMode == .customScale {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Scale")
                        Spacer()
                        Text(customCaptureScalePercentText)
                            .font(.body.monospacedDigit())
                    }

                    Slider(value: customCaptureScaleBinding, in: 0.1 ... 4.0, step: 0.05)

                    HStack {
                        Text("10%")
                        Spacer()
                        Text("100%")
                        Spacer()
                        Text("400%")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }

            Text(model.captureResolutionSummary)
                .font(.caption)
                .foregroundStyle(.secondary)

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
            if !model.hasScreenRecordingPermission {
                Text("Live windows will appear here after Screen Recording access is granted.")
                    .foregroundStyle(.secondary)
            } else if model.availableWindows.isEmpty {
                Text("No shareable windows are currently available.")
                    .foregroundStyle(.secondary)
                refreshTargetsButton
            } else {
                Picker("Window", selection: windowTargetBinding) {
                    ForEach(model.availableWindows) { window in
                        Text(window.displayName).tag(window.id)
                    }
                }

                HStack {
                    Spacer()
                    refreshTargetsButton
                }
            }
        }
    }

    private var applicationTargetPicker: some View {
        Group {
            if !model.hasScreenRecordingPermission {
                Text("Live applications will appear here after Screen Recording access is granted.")
                    .foregroundStyle(.secondary)
            } else if model.availableApplications.isEmpty {
                Text("No shareable applications are currently available.")
                    .foregroundStyle(.secondary)
                refreshTargetsButton
            } else {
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

                HStack {
                    Spacer()
                    refreshTargetsButton
                }
            }
        }
    }

    private var regionTargetPicker: some View {
        HStack(alignment: .top, spacing: 20) {
            regionPreviewColumn
                .frame(maxWidth: .infinity, alignment: .topLeading)

            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.6))
                .frame(width: 1)
                .padding(.vertical, 4)

            regionControlsColumn
                .frame(width: 240, alignment: .topLeading)
        }
    }

    private var regionPreviewColumn: some View {
        RegionSelectionPreview(
            displayID: model.regionTargetDisplaySelectionID,
            selectionRect: selectedRegionRect,
            aspectRatioPreset: model.preferences.regionAspectRatioPreset,
            captureResolutionMode: model.preferences.captureResolutionMode,
            customCaptureScale: model.preferences.customCaptureScale,
            hasScreenRecordingPermission: model.hasScreenRecordingPermission
        )
    }

    private var regionControlsColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            captureControlGroup("Mode") {
                Picker("Mode", selection: targetModeBinding) {
                    ForEach(CaptureTargetMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            captureControlGroup("Display") {
                Picker("Display", selection: regionTargetDisplayBinding) {
                    ForEach(model.availableDisplays) { display in
                        Text("\(display.name) (\(display.subtitle))").tag(display.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Selection")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Select Rectangle...") {
                    model.beginSelectRectangle()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func captureControlGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var selectedRegionRect: CGRect? {
        guard case .region(let target) = model.preferences.target, !target.rect.isEmpty else {
            return nil
        }

        return target.rect.cgRect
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

    private var captureResolutionModeBinding: Binding<CaptureResolutionMode> {
        Binding(
            get: { model.preferences.captureResolutionMode },
            set: { model.preferences.captureResolutionMode = $0 }
        )
    }

    private var customCaptureScaleBinding: Binding<Double> {
        Binding(
            get: { model.preferences.customCaptureScale },
            set: { model.preferences.customCaptureScale = $0 }
        )
    }

    private var customCaptureScalePercentText: String {
        "\(Int((model.preferences.customCaptureScale * 100).rounded()))%"
    }

    private var refreshTargetsButton: some View {
        Button(model.isRefreshingShareableContent ? "Refreshing..." : "Refresh Targets") {
            model.beginRefreshShareableContent()
        }
        .disabled(model.isRefreshingShareableContent)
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

private struct RegionSelectionPreview: View {
    let displayID: UInt32
    let selectionRect: CGRect?
    let aspectRatioPreset: RegionAspectRatioPreset
    let captureResolutionMode: CaptureResolutionMode
    let customCaptureScale: Double
    let hasScreenRecordingPermission: Bool

    @State private var snapshotImage: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                let outerRect = CGRect(origin: .zero, size: geometry.size)
                let contentRect = outerRect.insetBy(dx: 12, dy: 12)
                let previewFrame = fittedRect(for: imageSize, in: contentRect)

                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.quaternary.opacity(0.28))

                    if let snapshotImage {
                        Image(nsImage: snapshotImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: previewFrame.width, height: previewFrame.height)
                            .position(x: previewFrame.midX, y: previewFrame.midY)

                        if let overlayRect = overlayRect(in: previewFrame) {
                            Path { path in
                                path.addRect(overlayRect)
                            }
                            .fill(.white.opacity(0.12))

                            Path { path in
                                path.addRect(overlayRect)
                            }
                            .stroke(.blue, lineWidth: 2)
                        }
                    } else {
                        VStack(spacing: 6) {
                            Text(hasScreenRecordingPermission ? "Preview unavailable" : "Grant Screen Recording access")
                                .font(.callout.weight(.medium))
                            Text("The rectangle preview uses a live display snapshot.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                    }

                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                }
            }
            .frame(height: 168)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                if let sourcePixelRect {
                    HStack(spacing: 12) {
                        Text("Source: \(sourcePixelRect.size.formatted) px")
                            .font(.caption.monospacedDigit().weight(.semibold))
                        Text("@ \(sourcePixelRect.formattedOrigin)")
                            .font(.caption.monospacedDigit())
                        Spacer()
                    }
                } else {
                    Text("No region selected")
                        .font(.caption)
                }

                HStack(spacing: 12) {
                    if let outputPixelSize {
                        Text("Output: \(outputPixelSize.formatted) px (\(captureModeLabel))")
                            .font(.caption.monospacedDigit())
                    } else {
                        Text("Output: --")
                            .font(.caption.monospacedDigit())
                    }

                    Spacer()

                    Text("Aspect: \(aspectRatioPreset.title)")
                        .font(.caption.monospacedDigit())
                }
            }
            .foregroundStyle(.secondary)
        }
        .task(id: "\(displayID)-\(hasScreenRecordingPermission)") {
            await refreshSnapshot()
        }
    }

    private var imageSize: CGSize {
        if let snapshotImage {
            return snapshotImage.size
        }

        if let displaySize = displaySize {
            return displaySize
        }

        return CGSize(width: 16, height: 9)
    }

    private var displaySize: CGSize? {
        DisplayLocator.screen(for: displayID)?.frame.size
    }

    private var sourcePixelRect: PixelRect? {
        guard let selectionRect else {
            return nil
        }

        return DisplayLocator.captureSourcePixelRect(for: selectionRect, displayID: displayID)
    }

    private var outputPixelSize: PixelSize? {
        guard let selectionRect else {
            return nil
        }

        return DisplayLocator.outputPixelSize(
            for: selectionRect.size,
            displayID: displayID,
            resolutionMode: captureResolutionMode,
            customScale: customCaptureScale
        )
    }

    private var captureModeLabel: String {
        switch captureResolutionMode {
        case .customScale:
            let scalePercent = Int((customCaptureScale * 100).rounded())
            return "\(captureResolutionMode.shortTitle) \(scalePercent)%"
        case .exactPixels, .screenResolution:
            return captureResolutionMode.shortTitle
        }
    }

    @MainActor
    private func refreshSnapshot() async {
        guard hasScreenRecordingPermission,
              let image = await DisplayLocator.snapshotImage(for: displayID) else {
            snapshotImage = nil
            return
        }

        snapshotImage = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
    }

    private func fittedRect(for contentSize: CGSize, in availableRect: CGRect) -> CGRect {
        guard contentSize.width > 0, contentSize.height > 0 else {
            return availableRect
        }

        let scale = min(
            availableRect.width / contentSize.width,
            availableRect.height / contentSize.height
        )
        let size = CGSize(width: contentSize.width * scale, height: contentSize.height * scale)
        return CGRect(
            x: availableRect.midX - (size.width / 2),
            y: availableRect.midY - (size.height / 2),
            width: size.width,
            height: size.height
        )
    }

    private func overlayRect(in previewFrame: CGRect) -> CGRect? {
        guard let selectionRect,
              let displaySize = displaySize ?? snapshotImage?.size,
              displaySize.width > 0,
              displaySize.height > 0 else {
            return nil
        }

        let scaleX = previewFrame.width / displaySize.width
        let scaleY = previewFrame.height / displaySize.height

        return CGRect(
            x: previewFrame.minX + (selectionRect.minX * scaleX),
            y: previewFrame.minY + ((displaySize.height - selectionRect.maxY) * scaleY),
            width: selectionRect.width * scaleX,
            height: selectionRect.height * scaleY
        )
    }
}
