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
    var regionAspectRatioPreset: RegionAspectRatioPreset = .free
    var captureResolutionMode: CaptureResolutionMode = .exactPixels
    var customCaptureScale = 1.0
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

    private enum CodingKeys: String, CodingKey {
        case target
        case regionAspectRatioPreset
        case captureResolutionMode
        case customCaptureScale
        case outputDirectory
        case includeCursor
        case showMouseClicks
        case captureSystemAudio
        case captureMicrophone
        case maxFramesPerSecond
        case toggleRecordingShortcut
        case startRecordingShortcut
        case stopRecordingShortcut
        case showSettingsShortcut
        case automation
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        target = try container.decodeIfPresent(CaptureTarget.self, forKey: .target) ?? .display(DisplayCaptureTarget(displayID: 0))
        regionAspectRatioPreset = try container.decodeIfPresent(RegionAspectRatioPreset.self, forKey: .regionAspectRatioPreset) ?? .free
        captureResolutionMode = try container.decodeIfPresent(CaptureResolutionMode.self, forKey: .captureResolutionMode) ?? .exactPixels
        customCaptureScale = try container.decodeIfPresent(Double.self, forKey: .customCaptureScale) ?? 1.0
        outputDirectory = try container.decodeIfPresent(String.self, forKey: .outputDirectory) ?? RecordingPreferences.defaultOutputDirectory
        includeCursor = try container.decodeIfPresent(Bool.self, forKey: .includeCursor) ?? true
        showMouseClicks = try container.decodeIfPresent(Bool.self, forKey: .showMouseClicks) ?? false
        captureSystemAudio = try container.decodeIfPresent(Bool.self, forKey: .captureSystemAudio) ?? false
        captureMicrophone = try container.decodeIfPresent(Bool.self, forKey: .captureMicrophone) ?? false
        maxFramesPerSecond = try container.decodeIfPresent(Int.self, forKey: .maxFramesPerSecond) ?? 30
        toggleRecordingShortcut = try container.decodeIfPresent(HotKeyShortcut.self, forKey: .toggleRecordingShortcut) ?? .toggleDefault
        startRecordingShortcut = try container.decodeIfPresent(HotKeyShortcut.self, forKey: .startRecordingShortcut)
        stopRecordingShortcut = try container.decodeIfPresent(HotKeyShortcut.self, forKey: .stopRecordingShortcut)
        showSettingsShortcut = try container.decodeIfPresent(HotKeyShortcut.self, forKey: .showSettingsShortcut) ?? .settingsDefault
        automation = try container.decodeIfPresent(WindowAutomationRule.self, forKey: .automation) ?? WindowAutomationRule()
    }

    static var defaultOutputDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent("ScreenLog", isDirectory: true)
            .path
    }
}
