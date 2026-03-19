import AppKit
import Foundation

enum DisplayLocator {
    static func displayOptions() -> [DisplayOption] {
        NSScreen.screens.compactMap { screen in
            guard let displayID = screen.displayID else {
                return nil
            }

            let frame = screen.frame

            return DisplayOption(
                id: displayID,
                name: screen.localizedName,
                width: Int(frame.width),
                height: Int(frame.height)
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func normalizedDisplayID(_ displayID: UInt32) -> UInt32 {
        if displayID != 0, screen(for: displayID) != nil {
            return displayID
        }

        return mainDisplayID()
    }

    static func mainDisplayID() -> UInt32 {
        NSScreen.main?.displayID ?? NSScreen.screens.first?.displayID ?? 0
    }

    static func screen(for displayID: UInt32) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == displayID }
    }

    static func name(for displayID: UInt32) -> String {
        screen(for: displayID)?.localizedName ?? "Display \(displayID)"
    }

    static func scaleFactor(for displayID: UInt32) -> CGFloat {
        screen(for: displayID)?.backingScaleFactor ?? 2.0
    }
}

extension NSScreen {
    var displayID: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

