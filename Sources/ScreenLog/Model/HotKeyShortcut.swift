import AppKit
import Carbon
import Foundation

struct HotKeyShortcut: Codable, Equatable, Hashable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var keyEquivalent: String

    static let toggleDefault = HotKeyShortcut(
        keyCode: UInt32(kVK_ANSI_R),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey),
        keyEquivalent: "R"
    )

    static let settingsDefault = HotKeyShortcut(
        keyCode: UInt32(kVK_ANSI_S),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey),
        keyEquivalent: "S"
    )

    var displayString: String {
        "\(modifierSymbols)\(keyEquivalent)"
    }

    private var modifierSymbols: String {
        var symbols = ""
        if carbonModifiers & UInt32(controlKey) != 0 { symbols += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { symbols += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { symbols += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { symbols += "⌘" }
        return symbols
    }

    static func from(event: NSEvent) -> HotKeyShortcut? {
        let modifierFlags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard !modifierFlags.isEmpty else {
            return nil
        }

        guard let keyEquivalent = keyEquivalent(from: event) else {
            return nil
        }

        return HotKeyShortcut(
            keyCode: UInt32(event.keyCode),
            carbonModifiers: carbonModifiers(from: modifierFlags),
            keyEquivalent: keyEquivalent
        )
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0

        if flags.contains(.control) {
            modifiers |= UInt32(controlKey)
        }

        if flags.contains(.option) {
            modifiers |= UInt32(optionKey)
        }

        if flags.contains(.shift) {
            modifiers |= UInt32(shiftKey)
        }

        if flags.contains(.command) {
            modifiers |= UInt32(cmdKey)
        }

        return modifiers
    }

    private static func keyEquivalent(from event: NSEvent) -> String? {
        switch event.keyCode {
        case UInt16(kVK_LeftArrow):
            return "←"
        case UInt16(kVK_RightArrow):
            return "→"
        case UInt16(kVK_UpArrow):
            return "↑"
        case UInt16(kVK_DownArrow):
            return "↓"
        case UInt16(kVK_Space):
            return "Space"
        case UInt16(kVK_Return):
            return "↩"
        case UInt16(kVK_Tab):
            return "⇥"
        case UInt16(kVK_Delete):
            return "⌫"
        case UInt16(kVK_Escape):
            return "⎋"
        default:
            break
        }

        guard let characters = event.charactersIgnoringModifiers?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !characters.isEmpty else {
            return nil
        }

        return characters.uppercased()
    }
}
