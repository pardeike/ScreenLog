import Carbon
import Foundation

enum HotKeyAction: UInt32, CaseIterable, Sendable {
    case toggleRecording = 1
    case startRecording = 2
    case stopRecording = 3
    case showSettings = 4
}

@MainActor
final class HotKeyCenter {
    private static let signature = OSType(0x534C4F47)

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [HotKeyAction: EventHotKeyRef] = [:]
    private var handlers: [UInt32: @MainActor () -> Void] = [:]

    func register(shortcut: HotKeyShortcut?, for action: HotKeyAction, handler: @escaping @MainActor () -> Void) -> OSStatus {
        installEventHandlerIfNeeded()
        unregister(action)
        handlers[action.rawValue] = handler

        guard let shortcut else {
            return noErr
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status == noErr, let hotKeyRef {
            hotKeyRefs[action] = hotKeyRef
        }

        return status
    }

    func unregisterAll() {
        for action in HotKeyAction.allCases {
            unregister(action)
        }
    }

    private func unregister(_ action: HotKeyAction) {
        if let hotKeyRef = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(hotKeyRef)
        }
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else {
            return
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            hotKeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
    }

    fileprivate func handle(actionID: UInt32) {
        handlers[actionID]?()
    }
}

private let hotKeyEventHandler: EventHandlerUPP = { _, eventRef, userData in
    guard let userData, let eventRef else {
        return noErr
    }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        eventRef,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )

    guard status == noErr else {
        return status
    }

    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
    Task { @MainActor in
        center.handle(actionID: hotKeyID.id)
    }

    return noErr
}
