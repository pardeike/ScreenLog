import AppKit
import Foundation
import Observation
@preconcurrency import ScreenCaptureKit

@MainActor
@Observable
final class AppModel {
    enum ShortcutRole {
        case toggleRecording
        case startRecording
        case stopRecording
        case showSettings
    }

    var preferences: RecordingPreferences {
        didSet {
            let normalized = Self.normalized(preferences)
            if normalized != preferences {
                preferences = normalized
                return
            }

            persistPreferences()
        }
    }

    var availableDisplays: [DisplayOption] = []
    var availableWindows: [WindowOption] = []
    var availableApplications: [ApplicationOption] = []
    var shareableContentMessage = ""
    var isRefreshingShareableContent = false
    var isRecording = false
    var isRecorderBusy = false
    var recorderStateDescription = "Ready"
    var lastRecordingURL: URL?
    var lastErrorMessage: String?
    var automationMatchDescription: String?
    private var recorderLifecycleState: ScreenRecorder.State = .idle

    private let recorder = ScreenRecorder()
    private let hotKeyCenter = HotKeyCenter()
    private let areaSelectionService = AreaSelectionService()
    private let settingsWindowCoordinator = SettingsWindowCoordinator()
    private var automationTask: Task<Void, Never>?
    private var automationStartedCurrentRecording = false
    private var automationShouldStopCurrentRecording = false

    init() {
        preferences = Self.normalized(PreferencesStore.load())
        availableDisplays = DisplayLocator.displayOptions()
        wireRecorder()
        persistPreferences()
        beginRefreshShareableContent()
    }

    var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    var isMenuBarExtraVisible: Bool {
        switch recorderLifecycleState {
        case .recording, .finalizing:
            false
        case .idle, .starting:
            true
        }
    }

    var canStopRecording: Bool {
        switch recorderLifecycleState {
        case .starting, .recording, .finalizing:
            true
        case .idle:
            false
        }
    }

    var captureTargetMode: CaptureTargetMode {
        switch preferences.target {
        case .display:
            .display
        case .window:
            .window
        case .application:
            .application
        case .region:
            .region
        }
    }

    var displayTargetSelectionID: UInt32 {
        if case .display(let target) = preferences.target {
            return target.displayID
        }

        return DisplayLocator.mainDisplayID()
    }

    var windowTargetSelectionID: UInt32 {
        if case .window(let target) = preferences.target, let windowID = target.windowID {
            return windowID
        }

        return availableWindows.first?.id ?? 0
    }

    var applicationTargetSelectionID: String {
        if case .application(let target) = preferences.target {
            return target.bundleIdentifier
        }

        return availableApplications.first?.bundleIdentifier ?? ""
    }

    var applicationTargetDisplaySelectionID: UInt32 {
        if case .application(let target) = preferences.target {
            return target.displayID
        }

        return DisplayLocator.mainDisplayID()
    }

    var regionTargetDisplaySelectionID: UInt32 {
        if case .region(let target) = preferences.target {
            return target.displayID
        }

        return DisplayLocator.mainDisplayID()
    }

    var regionDescription: String {
        guard case .region(let target) = preferences.target else {
            return "No region selected."
        }

        guard !target.rect.isEmpty else {
            return "No region selected."
        }

        let rect = target.rect.cgRect
        let sourcePixels = DisplayLocator.captureSourcePixelRect(for: rect, displayID: target.displayID)
        let outputPixels = DisplayLocator.outputPixelSize(
            for: rect.size,
            displayID: target.displayID,
            resolutionMode: preferences.captureResolutionMode,
            customScale: preferences.customCaptureScale
        )

        if outputPixels == sourcePixels.size {
            return "\(sourcePixels.size.formatted) px on \(DisplayLocator.name(for: target.displayID))"
        }

        return "\(sourcePixels.size.formatted) px source -> \(outputPixels.formatted) px video on \(DisplayLocator.name(for: target.displayID))"
    }

    var captureResolutionSummary: String {
        switch preferences.captureResolutionMode {
        case .exactPixels:
            return "Video size matches the exact captured screen pixels."
        case .screenResolution:
            return "Video size matches the current macOS-scaled screen resolution."
        case .customScale:
            let scalePercent = Int((preferences.customCaptureScale * 100).rounded())
            return "Video size uses the captured screen pixels scaled to \(scalePercent)%."
        }
    }

    var captureTargetSummary: String {
        switch preferences.target {
        case .display(let target):
            return "Full display on \(DisplayLocator.name(for: target.displayID))"
        case .window(let target):
            let windowTitle = target.windowTitle?.isEmpty == false ? target.windowTitle! : "Selected window"
            if let applicationName = target.applicationName, !applicationName.isEmpty {
                return "\(applicationName) - \(windowTitle)"
            }
            return windowTitle
        case .application(let target):
            let name = target.applicationName?.isEmpty == false ? target.applicationName! : target.bundleIdentifier
            return "\(name) on \(DisplayLocator.name(for: target.displayID))"
        case .region(let target):
            if target.rect.isEmpty {
                return "Rectangle on \(DisplayLocator.name(for: target.displayID))"
            }

            let rect = target.rect.cgRect
            let sourcePixels = DisplayLocator.captureSourcePixelRect(for: rect, displayID: target.displayID)
            return "Rectangle \(sourcePixels.size.formatted) px on \(DisplayLocator.name(for: target.displayID))"
        }
    }

    func setCaptureTargetMode(_ mode: CaptureTargetMode) {
        let defaultDisplayID = preferredDisplayID()

        switch mode {
        case .display:
            preferences.target = .display(DisplayCaptureTarget(displayID: defaultDisplayID))
        case .window:
            if let option = availableWindows.first {
                preferences.target = .window(
                    WindowCaptureTarget(
                        windowID: option.id,
                        bundleIdentifier: option.bundleIdentifier,
                        windowTitle: option.title,
                        applicationName: option.applicationName
                    )
                )
            } else {
                preferences.target = .window(WindowCaptureTarget(windowID: nil, bundleIdentifier: nil, windowTitle: nil, applicationName: nil))
            }
        case .application:
            if let option = availableApplications.first {
                preferences.target = .application(
                    ApplicationCaptureTarget(
                        bundleIdentifier: option.bundleIdentifier,
                        applicationName: option.name,
                        displayID: defaultDisplayID
                    )
                )
            } else {
                preferences.target = .application(
                    ApplicationCaptureTarget(
                        bundleIdentifier: "",
                        applicationName: nil,
                        displayID: defaultDisplayID
                    )
                )
            }
        case .region:
            if case .region(let target) = preferences.target {
                preferences.target = .region(target)
            } else {
                preferences.target = .region(
                    RegionCaptureTarget(displayID: defaultDisplayID, rect: CodableRect())
                )
            }
        }
    }

    func setDisplayTarget(displayID: UInt32) {
        preferences.target = .display(DisplayCaptureTarget(displayID: displayID))
    }

    func setWindowTarget(windowID: UInt32) {
        guard let option = availableWindows.first(where: { $0.id == windowID }) else {
            return
        }

        preferences.target = .window(
            WindowCaptureTarget(
                windowID: option.id,
                bundleIdentifier: option.bundleIdentifier,
                windowTitle: option.title,
                applicationName: option.applicationName
            )
        )
    }

    func setApplicationTarget(bundleIdentifier: String) {
        guard let option = availableApplications.first(where: { $0.bundleIdentifier == bundleIdentifier }) else {
            return
        }

        preferences.target = .application(
            ApplicationCaptureTarget(
                bundleIdentifier: option.bundleIdentifier,
                applicationName: option.name,
                displayID: applicationTargetDisplaySelectionID
            )
        )
    }

    func setApplicationTargetDisplay(displayID: UInt32) {
        guard case .application(var target) = preferences.target else {
            return
        }

        target.displayID = displayID
        preferences.target = .application(target)
    }

    func setRegionTargetDisplay(displayID: UInt32) {
        let rect: CodableRect
        if case .region(let target) = preferences.target {
            rect = target.rect
        } else {
            rect = CodableRect()
        }

        preferences.target = .region(RegionCaptureTarget(displayID: displayID, rect: rect))
    }

    func updateShortcut(_ shortcut: HotKeyShortcut?, for role: ShortcutRole) {
        switch role {
        case .toggleRecording:
            if let shortcut {
                preferences.toggleRecordingShortcut = shortcut
            }
        case .startRecording:
            preferences.startRecordingShortcut = shortcut
        case .stopRecording:
            preferences.stopRecordingShortcut = shortcut
        case .showSettings:
            preferences.showSettingsShortcut = shortcut
        }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: preferences.outputDirectory, isDirectory: true)

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        preferences.outputDirectory = url.path
    }

    func revealOutputDirectory() {
        NSWorkspace.shared.open(URL(fileURLWithPath: preferences.outputDirectory, isDirectory: true))
    }

    func revealLastRecording() {
        guard let lastRecordingURL else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([lastRecordingURL])
    }

    func showSettingsWindow() {
        settingsWindowCoordinator.show(model: self)
    }

    func requestScreenRecordingPermission() {
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() {
            beginRefreshShareableContent()
        } else {
            lastErrorMessage = ScreenRecorderError.screenRecordingPermissionDenied.localizedDescription
        }
    }

    func beginStartRecording() {
        Task { [weak self] in
            await self?.startRecording(triggeredByAutomation: false, matchedWindow: nil)
        }
    }

    func beginStopRecording() {
        Task { [weak self] in
            await self?.stopRecording()
        }
    }

    func beginToggleRecording() {
        if isRecording {
            beginStopRecording()
        } else {
            beginStartRecording()
        }
    }

    func beginRefreshShareableContent() {
        Task { [weak self] in
            await self?.refreshShareableContent()
        }
    }

    func beginSelectRectangle() {
        Task { [weak self] in
            await self?.selectRectangle()
        }
    }

    private func wireRecorder() {
        recorder.onStateChange = { [weak self] state in
            self?.handleRecorderStateChange(state)
        }

        recorder.onRecordingFinished = { [weak self] outputURL in
            self?.lastRecordingURL = outputURL
            self?.recorderStateDescription = "Saved \(outputURL.lastPathComponent)"
        }

        recorder.onFailure = { [weak self] failure in
            self?.handleRecorderFailure(failure)
        }
    }

    private func handleRecorderStateChange(_ state: ScreenRecorder.State) {
        recorderLifecycleState = state

        switch state {
        case .idle:
            isRecording = false
            isRecorderBusy = false
            automationStartedCurrentRecording = false
            automationShouldStopCurrentRecording = false
            if lastErrorMessage == nil {
                recorderStateDescription = "Ready"
            }
        case .starting(let label):
            isRecording = false
            isRecorderBusy = true
            recorderStateDescription = "Starting \(label)..."
        case .recording(_, let label):
            isRecording = true
            isRecorderBusy = false
            recorderStateDescription = "Recording \(label)"
        case .finalizing(let label):
            isRecording = false
            isRecorderBusy = true
            recorderStateDescription = "Finalizing \(label)..."
        }
    }

    private func handleRecorderFailure(_ failure: RecorderFailure) {
        if shouldSuppressRecorderFailure(failure) {
            lastErrorMessage = nil
            return
        }

        lastErrorMessage = failure.description
    }

    private func persistPreferences() {
        PreferencesStore.save(preferences)
        availableDisplays = DisplayLocator.displayOptions()
        configureHotKeys()
        restartAutomationLoop()
    }

    private func configureHotKeys() {
        hotKeyCenter.unregisterAll()
        var seenShortcuts = Set<String>()

        registerShortcut(
            preferences.toggleRecordingShortcut,
            for: .toggleRecording,
            seenShortcuts: &seenShortcuts
        ) { [weak self] in
            self?.beginToggleRecording()
        }

        registerShortcut(
            preferences.startRecordingShortcut,
            for: .startRecording,
            seenShortcuts: &seenShortcuts
        ) { [weak self] in
            self?.beginStartRecording()
        }

        registerShortcut(
            preferences.stopRecordingShortcut,
            for: .stopRecording,
            seenShortcuts: &seenShortcuts
        ) { [weak self] in
            self?.beginStopRecording()
        }

        registerShortcut(
            preferences.showSettingsShortcut,
            for: .showSettings,
            seenShortcuts: &seenShortcuts
        ) { [weak self] in
            self?.showSettingsWindow()
        }
    }

    private func registerShortcut(
        _ shortcut: HotKeyShortcut?,
        for action: HotKeyAction,
        seenShortcuts: inout Set<String>,
        handler: @escaping @MainActor () -> Void
    ) {
        guard let shortcut else {
            _ = hotKeyCenter.register(shortcut: nil, for: action, handler: handler)
            return
        }

        let signature = "\(shortcut.keyCode)-\(shortcut.carbonModifiers)"
        guard seenShortcuts.insert(signature).inserted else {
            lastErrorMessage = "Duplicate shortcut \(shortcut.displayString) was ignored."
            _ = hotKeyCenter.register(shortcut: nil, for: action, handler: handler)
            return
        }

        let status = hotKeyCenter.register(shortcut: shortcut, for: action, handler: handler)
        if status != noErr {
            lastErrorMessage = "Could not register shortcut \(shortcut.displayString)."
        }
    }

    private func restartAutomationLoop() {
        automationTask?.cancel()
        automationTask = nil

        guard preferences.automation.isEnabled, preferences.automation.isConfigured else {
            automationMatchDescription = nil
            return
        }

        automationTask = Task.detached(priority: .utility) { [weak self] in
            guard let self else {
                return
            }

            var previousMatchID: UInt32?

            while !Task.isCancelled {
                let rule = await MainActor.run { self.preferences.automation }
                let currentMatch = WindowScanner.firstMatch(for: rule)

                await MainActor.run {
                    self.automationMatchDescription = currentMatch?.displayName
                }

                if let currentMatch, previousMatchID != currentMatch.windowID {
                    previousMatchID = currentMatch.windowID
                    let isRecording = await MainActor.run { self.isRecording || self.isRecorderBusy }
                    if !isRecording {
                        await MainActor.run {
                            if rule.startAction == .captureMatchedWindow {
                                self.beginAutomationStart(currentMatch)
                            } else {
                                self.beginAutomationStart(nil)
                            }
                        }
                    }
                } else if currentMatch == nil {
                    let shouldStop = await MainActor.run {
                        rule.stopWhenWindowDisappears && self.automationShouldStopCurrentRecording && self.isRecording
                    }

                    if shouldStop {
                        await MainActor.run {
                            self.beginStopRecording()
                        }
                    }

                    previousMatchID = nil
                }

                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func beginAutomationStart(_ matchedWindow: WindowMatch?) {
        Task { [weak self] in
            await self?.startRecording(triggeredByAutomation: true, matchedWindow: matchedWindow)
        }
    }

    private func startRecording(triggeredByAutomation: Bool, matchedWindow: WindowMatch?) async {
        guard !isRecording, !isRecorderBusy else {
            return
        }

        lastErrorMessage = nil
        let currentAutomationMatch = matchedWindow ?? WindowScanner.firstMatch(for: preferences.automation)
        let shouldStopWithAutomation = triggeredByAutomation || shouldStopRecordingWhenAutomationMatchDisappears(currentAutomationMatch)

        do {
            let outputURL = try await recorder.startRecording(
                with: preferences,
                matchedWindow: matchedWindow
            )
            lastRecordingURL = outputURL
            automationStartedCurrentRecording = triggeredByAutomation
            automationShouldStopCurrentRecording = shouldStopWithAutomation
        } catch {
            automationStartedCurrentRecording = false
            automationShouldStopCurrentRecording = false
            lastErrorMessage = error.localizedDescription
        }
    }

    private func stopRecording() async {
        guard isRecording || isRecorderBusy else {
            return
        }

        do {
            try await recorder.stopRecording()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func refreshShareableContent() async {
        availableDisplays = DisplayLocator.displayOptions()

        guard hasScreenRecordingPermission else {
            availableWindows = []
            availableApplications = []
            shareableContentMessage = "Grant Screen Recording permission to browse live windows and application targets."
            return
        }

        isRefreshingShareableContent = true
        defer {
            isRefreshingShareableContent = false
        }

        do {
            let content = try await SCShareableContent.current

            availableWindows = content.windows
                .filter { $0.isOnScreen && $0.windowLayer == 0 && $0.owningApplication != nil }
                .map { window in
                    WindowOption(
                        id: window.windowID,
                        applicationName: window.owningApplication?.applicationName ?? "Unknown App",
                        bundleIdentifier: window.owningApplication?.bundleIdentifier,
                        title: window.title ?? ""
                    )
                }
                .sorted { lhs, rhs in
                    lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
                }

            availableApplications = content.applications
                .filter { !$0.bundleIdentifier.isEmpty }
                .map { application in
                    ApplicationOption(
                        bundleIdentifier: application.bundleIdentifier,
                        name: application.applicationName
                    )
                }
                .sorted { lhs, rhs in
                    lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }

            shareableContentMessage = ""
        } catch {
            availableWindows = []
            availableApplications = []
            shareableContentMessage = error.localizedDescription
        }
    }

    private func selectRectangle() async {
        let displayID = regionTargetDisplaySelectionID
        let initialRect: CGRect?
        if case .region(let currentTarget) = preferences.target,
           currentTarget.displayID == displayID,
           !currentTarget.rect.isEmpty {
            initialRect = currentTarget.rect.cgRect
        } else {
            initialRect = nil
        }

        guard let selectionResult = await areaSelectionService.selectArea(
            on: displayID,
            initialRect: initialRect,
            initialAspectRatioPreset: preferences.regionAspectRatioPreset
        ) else {
            return
        }

        var updatedPreferences = preferences
        updatedPreferences.regionAspectRatioPreset = selectionResult.aspectRatioPreset

        if let target = selectionResult.target {
            updatedPreferences.target = .region(target)
        }

        preferences = updatedPreferences
    }

    private func preferredDisplayID() -> UInt32 {
        switch preferences.target {
        case .display(let target):
            target.displayID
        case .application(let target):
            target.displayID
        case .region(let target):
            target.displayID
        case .window:
            DisplayLocator.mainDisplayID()
        }
    }

    private static func normalized(_ preferences: RecordingPreferences) -> RecordingPreferences {
        var preferences = preferences
        preferences.maxFramesPerSecond = min(max(preferences.maxFramesPerSecond, 15), 60)
        if !preferences.customCaptureScale.isFinite {
            preferences.customCaptureScale = 1.0
        }
        preferences.customCaptureScale = min(max(preferences.customCaptureScale, 0.1), 4.0)

        switch preferences.target {
        case .display(var target):
            target.displayID = DisplayLocator.normalizedDisplayID(target.displayID)
            preferences.target = .display(target)
        case .application(var target):
            target.displayID = DisplayLocator.normalizedDisplayID(target.displayID)
            preferences.target = .application(target)
        case .region(var target):
            target.displayID = DisplayLocator.normalizedDisplayID(target.displayID)
            preferences.target = .region(target)
        case .window:
            break
        }

        return preferences
    }

    private func shouldStopRecordingWhenAutomationMatchDisappears(_ matchedWindow: WindowMatch?) -> Bool {
        guard preferences.automation.isEnabled,
              preferences.automation.stopWhenWindowDisappears,
              let matchedWindow else {
            return false
        }

        switch preferences.target {
        case .application(let target):
            return matchedWindow.bundleIdentifier == target.bundleIdentifier
        case .window(let target):
            if let windowID = target.windowID, windowID == matchedWindow.windowID {
                return true
            }

            let bundleMatches = target.bundleIdentifier == nil ||
                matchedWindow.bundleIdentifier == target.bundleIdentifier
            let titleMatches = target.windowTitle == nil ||
                matchedWindow.title == target.windowTitle

            return bundleMatches && titleMatches
        case .display, .region:
            return false
        }
    }

    private func shouldSuppressRecorderFailure(_ failure: RecorderFailure) -> Bool {
        guard failure.source == .streamStop,
              failure.domain == "CoreGraphicsErrorDomain",
              failure.code == 1000,
              automationShouldStopCurrentRecording,
              preferences.automation.isEnabled,
              preferences.automation.stopWhenWindowDisappears,
              WindowScanner.firstMatch(for: preferences.automation) == nil else {
            return false
        }

        return true
    }
}
