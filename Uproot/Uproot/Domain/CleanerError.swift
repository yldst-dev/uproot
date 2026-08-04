import Foundation

enum CleanerError: Error, Equatable, Sendable {
    case appNotFound(String)
    case pathNotAllowed(String)
    case protectedPath(String)
    case noIcon(String)
    case emptySelection
    case unsafeTarget(String)
    case noBundleID(String)
    case homeUnavailable
    case journalFailed(String)
    case appRunning(String)
    case settingsOpenFailed

    var isProtected: Bool {
        if case .protectedPath = self { return true }
        return false
    }

    var isPathNotAllowed: Bool {
        if case .pathNotAllowed = self { return true }
        return false
    }
}

extension CleanerError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .appNotFound(let path):
            String(localized: "app not found: \(path)")
        case .pathNotAllowed(let path):
            String(localized: "path outside allowed roots: \(path)")
        case .protectedPath(let path):
            String(localized: "path is protected by system integrity protection: \(path)")
        case .noIcon(let id):
            String(localized: "app has no icon resource: \(id)")
        case .emptySelection:
            String(localized: "no target selected")
        case .unsafeTarget(let path):
            String(localized: "refusing to remove an unsafe target: \"\(path)\"")
        case .noBundleID(let path):
            String(localized: "\(path): plist has no CFBundleIdentifier")
        case .homeUnavailable:
            String(localized: "cannot resolve the home directory")
        case .journalFailed(let reason):
            String(localized: "record deletion log: \(reason)")
        case .appRunning(let name):
            String(localized: "\(name) is still running; quit it before deleting")
        case .settingsOpenFailed:
            String(localized: "open the Full Disk Access settings")
        }
    }
}
