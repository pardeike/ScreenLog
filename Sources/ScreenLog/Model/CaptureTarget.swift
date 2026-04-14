import CoreGraphics
import Foundation

enum CaptureTargetMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case display
    case window
    case application
    case region

    var id: String { rawValue }

    var title: String {
        switch self {
        case .display:
            "Full Display"
        case .window:
            "Window"
        case .application:
            "Application"
        case .region:
            "Rectangle"
        }
    }
}

enum CaptureResolutionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case exactPixels
    case screenResolution
    case customScale

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exactPixels:
            "Exact Pixels"
        case .screenResolution:
            "Screen Resolution"
        case .customScale:
            "Custom Scale"
        }
    }

    var shortTitle: String {
        switch self {
        case .exactPixels:
            "Exact"
        case .screenResolution:
            "Screen"
        case .customScale:
            "Custom"
        }
    }
}

enum RegionAspectRatioPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case free
    case widescreen
    case standard
    case square

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free:
            "Free"
        case .widescreen:
            "16:9"
        case .standard:
            "4:3"
        case .square:
            "1:1"
        }
    }

    var ratio: CGFloat? {
        switch self {
        case .free:
            nil
        case .widescreen:
            16.0 / 9.0
        case .standard:
            4.0 / 3.0
        case .square:
            1.0
        }
    }
}

struct PixelSize: Equatable, Hashable, Sendable {
    var width: Int
    var height: Int

    var isEmpty: Bool {
        width <= 0 || height <= 0
    }

    var formatted: String {
        "\(width)x\(height)"
    }
}

struct PixelRect: Equatable, Hashable, Sendable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    var size: PixelSize {
        PixelSize(width: width, height: height)
    }

    var formattedOrigin: String {
        "\(x),\(y)"
    }
}

struct CodableRect: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(_ rect: CGRect = .zero) {
        self.x = rect.origin.x
        self.y = rect.origin.y
        self.width = rect.size.width
        self.height = rect.size.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    var isEmpty: Bool {
        width <= 0 || height <= 0
    }
}

struct DisplayCaptureTarget: Codable, Equatable, Hashable, Sendable {
    var displayID: UInt32
}

struct WindowCaptureTarget: Codable, Equatable, Hashable, Sendable {
    var windowID: UInt32?
    var bundleIdentifier: String?
    var windowTitle: String?
    var applicationName: String?
}

struct ApplicationCaptureTarget: Codable, Equatable, Hashable, Sendable {
    var bundleIdentifier: String
    var applicationName: String?
    var displayID: UInt32
}

struct RegionCaptureTarget: Codable, Equatable, Hashable, Sendable {
    var displayID: UInt32
    var rect: CodableRect
}

enum CaptureTarget: Codable, Equatable, Hashable, Sendable {
    case display(DisplayCaptureTarget)
    case window(WindowCaptureTarget)
    case application(ApplicationCaptureTarget)
    case region(RegionCaptureTarget)
}
