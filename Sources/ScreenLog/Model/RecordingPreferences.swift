import Foundation

struct WindowAutomationRule: Codable, Equatable, Hashable, Sendable {
    enum Action: String, Codable, CaseIterable, Identifiable, Sendable {
        case useCurrentTarget
        case captureMatchedWindow

        var id: String { rawValue }

        var title: String {
            switch self {
            case .useCurrentTarget:
                "Start Current Target"
            case .captureMatchedWindow:
                "Capture Matched Window"
            }
        }
    }

    var isEnabled = false
    var bundleIdentifier = ""
    var titleContains = ""
    var startAction: Action = .captureMatchedWindow
    var stopWhenWindowDisappears = true

    var isConfigured: Bool {
        !bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !titleContains.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct RecordingPreferences: Codable, Equatable, Sendable {
    var target: CaptureTarget = .display(DisplayCaptureTarget(displayID: 0))
    var outputDirectory: String = RecordingPreferences.defaultOutputDirectory
    var includeCursor = true
    var showMouseClicks = false
    var captureSystemAudio = false
    var captureMicrophone = false
    var maxFramesPerSecond = 30
    var toggleRecordingShortcut: HotKeyShortcut = .toggleDefault
    var startRecordingShortcut: HotKeyShortcut?
    var stopRecordingShortcut: HotKeyShortcut?
    var showSettingsShortcut: HotKeyShortcut? = .settingsDefault
    var automation = WindowAutomationRule()

    static var defaultOutputDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent("ScreenLog", isDirectory: true)
            .path
    }
}

