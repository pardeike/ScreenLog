import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
@preconcurrency import ScreenCaptureKit

enum ScreenRecorderError: LocalizedError {
    case recordingAlreadyActive
    case screenRecordingPermissionDenied
    case microphonePermissionDenied
    case targetUnavailable(String)
    case invalidRegion
    case failedToCreateOutputDirectory
    case failedToStartRecording

    var errorDescription: String? {
        switch self {
        case .recordingAlreadyActive:
            "A recording is already in progress."
        case .screenRecordingPermissionDenied:
            "Screen Recording permission is required. Open System Settings > Privacy & Security > Screen Recording."
        case .microphonePermissionDenied:
            "Microphone permission is required when microphone capture is enabled."
        case .targetUnavailable(let description):
            "The selected capture target is unavailable: \(description)."
        case .invalidRegion:
            "Select a valid capture rectangle before starting a region recording."
        case .failedToCreateOutputDirectory:
            "The output directory could not be created."
        case .failedToStartRecording:
            "The recording session failed to start."
        }
    }
}

struct RecorderFailure: Sendable {
    enum Source: Sendable {
        case streamStop
        case recordingOutput
    }

    var source: Source
    var domain: String
    var code: Int
    var description: String

    init(source: Source, error: Error) {
        let nsError = error as NSError
        self.source = source
        self.domain = nsError.domain
        self.code = nsError.code
        self.description = nsError.localizedDescription
    }
}

final class ScreenRecorder: NSObject, @unchecked Sendable, SCRecordingOutputDelegate, SCStreamDelegate {
    enum State: Equatable {
        case idle
        case starting(String)
        case recording(URL, String)
        case finalizing(String)
    }

    @MainActor var onStateChange: ((State) -> Void)?
    @MainActor var onRecordingFinished: ((URL) -> Void)?
    @MainActor var onFailure: ((RecorderFailure) -> Void)?

    @MainActor private var state: State = .idle {
        didSet {
            onStateChange?(state)
        }
    }

    @MainActor private var stream: SCStream?
    @MainActor private var recordingOutput: SCRecordingOutput?
    @MainActor private var currentOutputURL: URL?
    @MainActor private var finalizingOutputURL: URL?
    @MainActor private var currentCaptureLabel: String?
    @MainActor private var recordingFinishedTimeoutTask: Task<Void, Never>?

    @MainActor
    func startRecording(with preferences: RecordingPreferences, matchedWindow: WindowMatch? = nil) async throws -> URL {
        guard stream == nil else {
            throw ScreenRecorderError.recordingAlreadyActive
        }

        state = .starting("recording")
        try Self.ensureScreenRecordingAccess()

        if preferences.captureMicrophone {
            try await Self.ensureMicrophoneAccess()
        }

        let shareableContent = try await SCShareableContent.current
        let resolvedCapture = try resolveCapture(
            in: shareableContent,
            preferences: preferences,
            matchedWindow: matchedWindow
        )
        state = .starting(resolvedCapture.label)

        let outputURL = try Self.makeOutputURL(directoryPath: preferences.outputDirectory)
        let stream = SCStream(
            filter: resolvedCapture.contentFilter,
            configuration: resolvedCapture.configuration,
            delegate: self
        )

        let recordingConfiguration = SCRecordingOutputConfiguration()
        recordingConfiguration.outputURL = outputURL
        recordingConfiguration.outputFileType = .mp4
        recordingConfiguration.videoCodecType = .h264

        let recordingOutput = SCRecordingOutput(configuration: recordingConfiguration, delegate: self)

        do {
            try stream.addRecordingOutput(recordingOutput)
        } catch {
            throw error
        }

        self.stream = stream
        self.recordingOutput = recordingOutput
        self.currentOutputURL = outputURL
        self.finalizingOutputURL = outputURL
        self.currentCaptureLabel = resolvedCapture.label

        do {
            try await stream.startCapture()
            return outputURL
        } catch {
            resetSession()
            throw error
        }
    }

    @MainActor
    func stopRecording() async throws {
        guard let stream else {
            return
        }

        state = .finalizing(currentCaptureLabel ?? "recording")

        do {
            try await stream.stopCapture()
        } catch {
            resetSession()
            throw error
        }
        startRecordingFinishedTimeoutIfNeeded()
    }

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            guard case .starting = state,
                  let outputURL = currentOutputURL,
                  let label = currentCaptureLabel else {
                return
            }

            state = .recording(outputURL, label)
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            let outputURL = finalizingOutputURL
            resetSession()

            if let outputURL {
                onRecordingFinished?(outputURL)
            }
        }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in
            onFailure?(RecorderFailure(source: .recordingOutput, error: error))
            resetSession()
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            onFailure?(RecorderFailure(source: .streamStop, error: error))
            resetSession()
        }
    }

    @MainActor
    private func clearSession() {
        stream = nil
        recordingOutput = nil
        currentOutputURL = nil
    }

    @MainActor
    private func resetSession() {
        recordingFinishedTimeoutTask?.cancel()
        recordingFinishedTimeoutTask = nil
        clearSession()
        finalizingOutputURL = nil
        currentCaptureLabel = nil
        state = .idle
    }

    @MainActor
    private func startRecordingFinishedTimeoutIfNeeded() {
        recordingFinishedTimeoutTask?.cancel()

        guard case .finalizing = state, finalizingOutputURL != nil else {
            recordingFinishedTimeoutTask = nil
            return
        }

        recordingFinishedTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self,
                  case .finalizing = self.state,
                  self.finalizingOutputURL != nil else {
                return
            }

            self.resetSession()
        }
    }

    @MainActor
    private func resolveCapture(
        in content: SCShareableContent,
        preferences: RecordingPreferences,
        matchedWindow: WindowMatch?
    ) throws -> ResolvedCapture {
        if let matchedWindow {
            return try resolveMatchedWindow(matchedWindow, in: content, preferences: preferences)
        }

        switch preferences.target {
        case .display(let target):
            return try resolveDisplayTarget(target, in: content, preferences: preferences)
        case .window(let target):
            return try resolveWindowTarget(target, in: content, preferences: preferences)
        case .application(let target):
            return try resolveApplicationTarget(target, in: content, preferences: preferences)
        case .region(let target):
            return try resolveRegionTarget(target, in: content, preferences: preferences)
        }
    }

    @MainActor
    private func resolveDisplayTarget(
        _ target: DisplayCaptureTarget,
        in content: SCShareableContent,
        preferences: RecordingPreferences
    ) throws -> ResolvedCapture {
        let displayID = DisplayLocator.normalizedDisplayID(target.displayID)
        guard let screen = DisplayLocator.screen(for: displayID) else {
            throw ScreenRecorderError.targetUnavailable("display \(displayID)")
        }

        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenRecorderError.targetUnavailable("display \(displayID)")
        }
        let scaleFactor = DisplayLocator.scaleFactor(for: displayID)
        let configuration = baseConfiguration(preferences: preferences)
        let outputPixelSize = outputPixelSize(
            for: screen.frame.size,
            scaleFactor: scaleFactor,
            preferences: preferences
        )
        configuration.width = size_t(outputPixelSize.width)
        configuration.height = size_t(outputPixelSize.height)

        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])

        return ResolvedCapture(
            contentFilter: filter,
            configuration: configuration,
            label: "display \(DisplayLocator.name(for: displayID))"
        )
    }

    @MainActor
    private func resolveWindowTarget(
        _ target: WindowCaptureTarget,
        in content: SCShareableContent,
        preferences: RecordingPreferences
    ) throws -> ResolvedCapture {
        guard let window = findWindow(in: content.windows, target: target) else {
            throw ScreenRecorderError.targetUnavailable(target.applicationName ?? target.windowTitle ?? "window")
        }

        let scaleFactor = DisplayLocator.scaleFactor(forGlobalRect: window.frame)
        let configuration = baseConfiguration(preferences: preferences)
        let outputPixelSize = outputPixelSize(
            for: window.frame.size,
            scaleFactor: scaleFactor,
            preferences: preferences
        )
        configuration.width = size_t(outputPixelSize.width)
        configuration.height = size_t(outputPixelSize.height)
        configuration.scalesToFit = false
        configuration.ignoreShadowsSingleWindow = true

        let label = [
            window.owningApplication?.applicationName,
            window.title
        ]
        .compactMap { $0 }
        .filter { !$0.isEmpty }
        .joined(separator: " - ")

        return ResolvedCapture(
            contentFilter: SCContentFilter(desktopIndependentWindow: window),
            configuration: configuration,
            label: label.isEmpty ? "window capture" : label
        )
    }

    @MainActor
    private func resolveApplicationTarget(
        _ target: ApplicationCaptureTarget,
        in content: SCShareableContent,
        preferences: RecordingPreferences
    ) throws -> ResolvedCapture {
        let displayID = DisplayLocator.normalizedDisplayID(target.displayID)
        guard let screen = DisplayLocator.screen(for: displayID) else {
            throw ScreenRecorderError.targetUnavailable("display \(displayID)")
        }

        guard let application = content.applications.first(where: { $0.bundleIdentifier == target.bundleIdentifier }) else {
            throw ScreenRecorderError.targetUnavailable(target.applicationName ?? target.bundleIdentifier)
        }

        let configuration = baseConfiguration(preferences: preferences)
        let scaleFactor = DisplayLocator.scaleFactor(for: displayID)
        let outputPixelSize = outputPixelSize(
            for: screen.frame.size,
            scaleFactor: scaleFactor,
            preferences: preferences
        )
        configuration.width = size_t(outputPixelSize.width)
        configuration.height = size_t(outputPixelSize.height)

        let filter = SCContentFilter(
            display: try display(in: content, displayID: displayID),
            including: [application],
            exceptingWindows: []
        )

        return ResolvedCapture(
            contentFilter: filter,
            configuration: configuration,
            label: target.applicationName ?? target.bundleIdentifier
        )
    }

    @MainActor
    private func resolveRegionTarget(
        _ target: RegionCaptureTarget,
        in content: SCShareableContent,
        preferences: RecordingPreferences
    ) throws -> ResolvedCapture {
        let displayID = DisplayLocator.normalizedDisplayID(target.displayID)
        guard !target.rect.isEmpty else {
            throw ScreenRecorderError.invalidRegion
        }

        let scaleFactor = DisplayLocator.scaleFactor(for: displayID)
        let editorRect = DisplayLocator.pixelAlignedRect(target.rect.cgRect, scaleFactor: scaleFactor)
        let captureRect = DisplayLocator.captureSourceRect(for: editorRect, displayID: displayID)
        let configuration = baseConfiguration(preferences: preferences)
        let outputPixelSize = outputPixelSize(
            for: editorRect.size,
            scaleFactor: scaleFactor,
            preferences: preferences
        )
        let sourcePixelRect = DisplayLocator.sourcePixelRect(for: captureRect, scaleFactor: scaleFactor)
        configuration.width = size_t(outputPixelSize.width)
        configuration.height = size_t(outputPixelSize.height)
        configuration.sourceRect = captureRect

        let filter = SCContentFilter(
            display: try display(in: content, displayID: displayID),
            excludingApplications: [],
            exceptingWindows: []
        )

        let label: String
        if outputPixelSize == sourcePixelRect.size {
            label = "\(sourcePixelRect.size.formatted) px on \(DisplayLocator.name(for: displayID))"
        } else {
            label = "\(outputPixelSize.formatted) px video from \(sourcePixelRect.size.formatted) px on \(DisplayLocator.name(for: displayID))"
        }
        return ResolvedCapture(contentFilter: filter, configuration: configuration, label: label)
    }

    @MainActor
    private func resolveMatchedWindow(
        _ matchedWindow: WindowMatch,
        in content: SCShareableContent,
        preferences: RecordingPreferences
    ) throws -> ResolvedCapture {
        let target = WindowCaptureTarget(
            windowID: matchedWindow.windowID,
            bundleIdentifier: matchedWindow.bundleIdentifier,
            windowTitle: matchedWindow.title,
            applicationName: matchedWindow.applicationName
        )

        return try resolveWindowTarget(target, in: content, preferences: preferences)
    }

    @MainActor
    private func findWindow(in windows: [SCWindow], target: WindowCaptureTarget) -> SCWindow? {
        if let windowID = target.windowID,
           let exactMatch = windows.first(where: { $0.windowID == windowID }) {
            return exactMatch
        }

        return windows.first { window in
            let bundleMatches = target.bundleIdentifier == nil ||
                window.owningApplication?.bundleIdentifier == target.bundleIdentifier
            let titleMatches = target.windowTitle == nil ||
                window.title == target.windowTitle
            return bundleMatches && titleMatches
        }
    }

    @MainActor
    private func display(in content: SCShareableContent, displayID: UInt32) throws -> SCDisplay {
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenRecorderError.targetUnavailable("display \(displayID)")
        }
        return display
    }

    @MainActor
    private func baseConfiguration(preferences: RecordingPreferences) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(preferences.maxFramesPerSecond))
        configuration.showsCursor = preferences.includeCursor
        configuration.showMouseClicks = preferences.showMouseClicks
        configuration.capturesAudio = preferences.captureSystemAudio
        configuration.captureMicrophone = preferences.captureMicrophone
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.excludesCurrentProcessAudio = true
        configuration.queueDepth = 8
        return configuration
    }

    private func outputPixelSize(
        for logicalSize: CGSize,
        scaleFactor: CGFloat,
        preferences: RecordingPreferences
    ) -> PixelSize {
        DisplayLocator.outputPixelSize(
            for: logicalSize,
            scaleFactor: scaleFactor,
            resolutionMode: preferences.captureResolutionMode,
            customScale: preferences.customCaptureScale
        )
    }

    private static func ensureScreenRecordingAccess() throws {
        if CGPreflightScreenCaptureAccess() {
            return
        }

        guard CGRequestScreenCaptureAccess() else {
            throw ScreenRecorderError.screenRecordingPermissionDenied
        }
    }

    private static func ensureMicrophoneAccess() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw ScreenRecorderError.microphonePermissionDenied
            }
        case .denied, .restricted:
            throw ScreenRecorderError.microphonePermissionDenied
        @unknown default:
            throw ScreenRecorderError.microphonePermissionDenied
        }
    }

    private static func makeOutputURL(directoryPath: String) throws -> URL {
        let outputDirectoryURL = URL(fileURLWithPath: directoryPath, isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: outputDirectoryURL,
                withIntermediateDirectories: true
            )
        } catch {
            throw ScreenRecorderError.failedToCreateOutputDirectory
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        let filename = "ScreenLog_\(timestamp)_\(UUID().uuidString.prefix(6)).mp4"
        return outputDirectoryURL.appendingPathComponent(filename, isDirectory: false)
    }
}

private struct ResolvedCapture {
    var contentFilter: SCContentFilter
    var configuration: SCStreamConfiguration
    var label: String
}
