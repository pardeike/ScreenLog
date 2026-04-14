import AppKit
import Foundation
@preconcurrency import ScreenCaptureKit

enum DisplayLocator {
    static func displayOptions() -> [DisplayOption] {
        NSScreen.screens.compactMap { screen in
            guard let displayID = screen.displayID else {
                return nil
            }

            let frame = screen.frame
            let scaleFactor = screen.backingScaleFactor

            return DisplayOption(
                id: displayID,
                name: screen.localizedName,
                width: Int((frame.width * scaleFactor).rounded()),
                height: Int((frame.height * scaleFactor).rounded())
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

    static func scaleFactor(forGlobalRect rect: CGRect) -> CGFloat {
        let bestMatch = NSScreen.screens
            .map { screen in
                (screen: screen, area: screen.frame.intersection(rect).area)
            }
            .max { lhs, rhs in
                lhs.area < rhs.area
            }

        guard let bestMatch, bestMatch.area > 0 else {
            return NSScreen.main?.backingScaleFactor ?? 2.0
        }

        return bestMatch.screen.backingScaleFactor
    }

    static func pixelAligned(_ value: CGFloat, scaleFactor: CGFloat) -> CGFloat {
        guard scaleFactor > 0 else {
            return value.rounded()
        }

        return (value * scaleFactor).rounded() / scaleFactor
    }

    static func pixelAlignedRect(_ rect: CGRect, scaleFactor: CGFloat) -> CGRect {
        let standardizedRect = rect.standardized
        let minX = pixelAligned(standardizedRect.minX, scaleFactor: scaleFactor)
        let minY = pixelAligned(standardizedRect.minY, scaleFactor: scaleFactor)
        let maxX = pixelAligned(standardizedRect.maxX, scaleFactor: scaleFactor)
        let maxY = pixelAligned(standardizedRect.maxY, scaleFactor: scaleFactor)

        return CGRect(
            x: minX,
            y: minY,
            width: max(0, maxX - minX),
            height: max(0, maxY - minY)
        )
    }

    static func captureSourceRect(for rect: CGRect, displayID: UInt32) -> CGRect {
        let scaleFactor = scaleFactor(for: displayID)
        let alignedRect = pixelAlignedRect(rect, scaleFactor: scaleFactor)

        guard let screen = screen(for: displayID) else {
            return alignedRect
        }

        // ScreenCaptureKit display sourceRect uses a top-left Y origin, while the editor uses AppKit's local bottom-left space.
        let displayHeight = pixelAligned(screen.frame.height, scaleFactor: scaleFactor)
        let flippedY = max(0, min(displayHeight - alignedRect.height, displayHeight - alignedRect.maxY))

        return CGRect(
            x: alignedRect.minX,
            y: flippedY,
            width: alignedRect.width,
            height: alignedRect.height
        )
    }

    static func sourcePixelRect(for rect: CGRect, displayID: UInt32) -> PixelRect {
        sourcePixelRect(for: rect, scaleFactor: scaleFactor(for: displayID))
    }

    static func sourcePixelRect(for rect: CGRect, scaleFactor: CGFloat) -> PixelRect {
        let alignedRect = pixelAlignedRect(rect, scaleFactor: scaleFactor)
        let minX = Int((alignedRect.minX * scaleFactor).rounded())
        let minY = Int((alignedRect.minY * scaleFactor).rounded())
        let maxX = Int((alignedRect.maxX * scaleFactor).rounded())
        let maxY = Int((alignedRect.maxY * scaleFactor).rounded())

        return PixelRect(
            x: minX,
            y: minY,
            width: max(0, maxX - minX),
            height: max(0, maxY - minY)
        )
    }

    static func captureSourcePixelRect(for rect: CGRect, displayID: UInt32) -> PixelRect {
        sourcePixelRect(for: captureSourceRect(for: rect, displayID: displayID), displayID: displayID)
    }

    static func sourcePixelSize(for logicalSize: CGSize, displayID: UInt32) -> PixelSize {
        sourcePixelSize(for: logicalSize, scaleFactor: scaleFactor(for: displayID))
    }

    static func sourcePixelSize(for logicalSize: CGSize, scaleFactor: CGFloat) -> PixelSize {
        guard logicalSize.width > 0, logicalSize.height > 0 else {
            return PixelSize(width: 0, height: 0)
        }

        return PixelSize(
            width: max(1, Int((logicalSize.width * scaleFactor).rounded())),
            height: max(1, Int((logicalSize.height * scaleFactor).rounded()))
        )
    }

    static func outputPixelSize(
        for logicalSize: CGSize,
        displayID: UInt32,
        resolutionMode: CaptureResolutionMode,
        customScale: Double
    ) -> PixelSize {
        outputPixelSize(
            for: logicalSize,
            scaleFactor: scaleFactor(for: displayID),
            resolutionMode: resolutionMode,
            customScale: customScale
        )
    }

    static func outputPixelSize(
        for logicalSize: CGSize,
        scaleFactor: CGFloat,
        resolutionMode: CaptureResolutionMode,
        customScale: Double
    ) -> PixelSize {
        guard logicalSize.width > 0, logicalSize.height > 0 else {
            return PixelSize(width: 0, height: 0)
        }

        let exactPixelSize = sourcePixelSize(for: logicalSize, scaleFactor: scaleFactor)

        switch resolutionMode {
        case .exactPixels:
            return exactPixelSize
        case .screenResolution:
            return PixelSize(
                width: max(1, Int(logicalSize.width.rounded())),
                height: max(1, Int(logicalSize.height.rounded()))
            )
        case .customScale:
            return PixelSize(
                width: max(1, Int((Double(exactPixelSize.width) * customScale).rounded())),
                height: max(1, Int((Double(exactPixelSize.height) * customScale).rounded()))
            )
        }
    }

    static func snapshotImage(for displayID: UInt32) async -> CGImage? {
        let screenFrame: CGRect? = await MainActor.run { screen(for: displayID)?.frame }
        guard let screenFrame else {
            return nil
        }

        if #available(macOS 15.2, *) {
            return await withCheckedContinuation { continuation in
                SCScreenshotManager.captureImage(in: screenFrame) { image, _ in
                    continuation.resume(returning: image)
                }
            }
        }

        do {
            let content = try await SCShareableContent.current
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                return nil
            }

            let scaleFactor: CGFloat = await MainActor.run { Self.scaleFactor(for: displayID) }
            let configuration = SCStreamConfiguration()
            configuration.width = size_t(screenFrame.width * scaleFactor)
            configuration.height = size_t(screenFrame.height * scaleFactor)

            let filter = SCContentFilter(
                display: display,
                excludingApplications: [],
                exceptingWindows: []
            )

            return await withCheckedContinuation { continuation in
                SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: configuration
                ) { image, _ in
                    continuation.resume(returning: image)
                }
            }
        } catch {
            return nil
        }
    }
}

extension NSScreen {
    var displayID: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

private extension CGRect {
    var area: CGFloat {
        max(0, width) * max(0, height)
    }
}
