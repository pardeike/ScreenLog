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

