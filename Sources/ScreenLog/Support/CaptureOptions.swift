import Foundation

struct DisplayOption: Identifiable, Equatable, Hashable, Sendable {
    var id: UInt32
    var name: String
    var width: Int
    var height: Int

    var subtitle: String {
        "\(width)x\(height)"
    }
}

struct WindowOption: Identifiable, Equatable, Hashable, Sendable {
    var id: UInt32
    var applicationName: String
    var bundleIdentifier: String?
    var title: String

    var displayName: String {
        if title.isEmpty {
            applicationName
        } else {
            "\(applicationName) - \(title)"
        }
    }
}

struct ApplicationOption: Identifiable, Equatable, Hashable, Sendable {
    var id: String { bundleIdentifier }
    var bundleIdentifier: String
    var name: String
}

struct WindowMatch: Identifiable, Equatable, Hashable, Sendable {
    var id: UInt32 { windowID }
    var windowID: UInt32
    var processID: Int32
    var applicationName: String
    var bundleIdentifier: String?
    var title: String

    var displayName: String {
        if title.isEmpty {
            applicationName
        } else {
            "\(applicationName) - \(title)"
        }
    }
}

