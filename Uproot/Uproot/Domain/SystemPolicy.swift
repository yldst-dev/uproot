import Foundation

protocol SystemProtectionProbe: Sendable {
    func isRestricted(_ path: String) -> Bool
}

enum SystemPolicy {
    static let systemAppRoots = ["/System/Applications", "/System/Library"]

    static func isSystemPath(_ appPath: String) -> Bool {
        var path = appPath
        while path.hasSuffix("/") {
            path.removeLast()
        }
        for root in systemAppRoots {
            if path == root || path.hasPrefix(root + "/") {
                return true
            }
        }
        return false
    }

    static func isUndeletableApp(appPath: String, protection: any SystemProtectionProbe) -> Bool {
        if isSystemPath(appPath) {
            return true
        }
        return protection.isRestricted(appPath)
    }
}
