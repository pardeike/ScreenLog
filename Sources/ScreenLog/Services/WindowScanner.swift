import AppKit
import CoreGraphics
import Foundation

enum WindowScanner {
    static func currentWindows() -> [WindowMatch] {
        guard let windowInfo = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        return windowInfo.compactMap { dictionary in
            guard let layer = dictionary[kCGWindowLayer as String] as? Int, layer == 0,
                  let windowID = dictionary[kCGWindowNumber as String] as? UInt32,
                  let processID = dictionary[kCGWindowOwnerPID as String] as? Int32,
                  let ownerName = dictionary[kCGWindowOwnerName as String] as? String else {
                return nil
            }

            let title = (dictionary[kCGWindowName as String] as? String) ?? ""
            let bundleIdentifier = NSRunningApplication(processIdentifier: processID)?.bundleIdentifier

            return WindowMatch(
                windowID: windowID,
                processID: processID,
                applicationName: ownerName,
                bundleIdentifier: bundleIdentifier,
                title: title
            )
        }
    }

    static func firstMatch(for rule: WindowAutomationRule) -> WindowMatch? {
        currentWindows().first { window in
            matches(window, rule: rule)
        }
    }

    private static func matches(_ window: WindowMatch, rule: WindowAutomationRule) -> Bool {
        let bundleFilter = rule.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleFilter = rule.titleContains.trimmingCharacters(in: .whitespacesAndNewlines)

        let bundleMatches = bundleFilter.isEmpty ||
            window.bundleIdentifier?.localizedCaseInsensitiveCompare(bundleFilter) == .orderedSame

        let titleMatches = titleFilter.isEmpty ||
            window.title.localizedCaseInsensitiveContains(titleFilter)

        return bundleMatches && titleMatches
    }
}
