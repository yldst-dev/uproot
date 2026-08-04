import Foundation

struct PathPolicy: Sendable {
    let home: String
    private let reservedPaths: Set<String>
    private let exactCacheTargets: Set<String>

    static let live = PathPolicy(home: NSHomeDirectory())

    init(home rawHome: String?) {
        if let rawHome, !rawHome.isEmpty {
            self.home = Self.privatize(Self.lexicallyClean(rawHome))
        } else {
            self.home = ""
        }
        self.reservedPaths = Self.reserved(home: home)
        self.exactCacheTargets = Self.cacheExactTargets(home: home)
    }

    static let deniedRoots = ["/System", "/bin", "/sbin", "/usr", "/private/etc", "/Library/Apple"]
    static let receiptRoots = ["/private/var/db/receipts", "/private/var/db/BootCaches"]
    static let cacheChildRoots = ["/private/var/log", "/private/var/tmp", "/Library/Logs"]
    static let cacheHomeRoots = [
        ".npm", ".yarn", ".pnpm-store", ".cargo", ".gradle", ".m2", ".nuget", ".pub-cache", ".cache",
    ]
    static let cacheExactExtras = ["/.Spotlight-V100"]
    static let neverTouchExact = ["/System/Library/Caches", "/Library/Caches/com.apple.kext.caches"]
    static let neverTouchHome = ["Library/Caches/CloudKit", "Library/Caches/com.apple.nsurlsessiond"]
    static let neverTouchHomePrefixes = [
        "Library/Caches/com.apple.LaunchServices", "Library/Caches/com.apple.iconservices",
    ]
    static let tccProtectedDirs = [
        "Library/Containers", "Library/Group Containers", "Library/Application Scripts",
        "Library/Mail", "Library/Safari", "Library/Suggestions", "Library/Cookies",
    ]

    static func lexicallyClean(_ path: String) -> String {
        if path.isEmpty { return "." }
        let rooted = path.hasPrefix("/")
        var kept: [Substring] = []
        for component in path.split(separator: "/") {
            switch component {
            case ".":
                continue
            case "..":
                if let last = kept.last, last != ".." {
                    kept.removeLast()
                } else if !rooted {
                    kept.append(component)
                }
            default:
                kept.append(component)
            }
        }
        let joined = kept.joined(separator: "/")
        if rooted { return "/" + joined }
        return joined.isEmpty ? "." : joined
    }

    static func directory(of path: String) -> String {
        let clean = lexicallyClean(path)
        guard let index = clean.lastIndex(of: "/") else { return "." }
        if index == clean.startIndex { return "/" }
        return String(clean[..<index])
    }

    static func privatize(_ path: String) -> String {
        for alias in ["/tmp", "/var", "/etc"] {
            if path == alias || path.hasPrefix(alias + "/") {
                return "/private" + path
            }
        }
        return path
    }

    static func under(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }

    func join(_ components: String...) -> String {
        Self.lexicallyClean(([home] + components).joined(separator: "/"))
    }

    func expand(_ path: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") {
            return Self.lexicallyClean(home + "/" + String(path.dropFirst(2)))
        }
        return path
    }

    func abbreviate(_ path: String) -> String {
        if !home.isEmpty, path == home || path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    func normalize(_ path: String) -> String {
        Self.privatize(Self.lexicallyClean(expand(path)))
    }

    func isProtected(_ path: String) -> Bool {
        let p = normalize(path)
        for root in Self.deniedRoots where Self.under(p, root) {
            return true
        }
        if !home.isEmpty, Self.under(p, home) {
            return false
        }
        if Self.under(p, "/private/var") {
            for allowed in Self.receiptRoots where Self.under(p, allowed) {
                return false
            }
            return true
        }
        return false
    }

    func rootAnchors() -> [String] {
        var roots = ["/Applications", "/Library", "/private/tmp"]
        roots.append(contentsOf: Self.receiptRoots)
        if !home.isEmpty {
            roots.append(join("Library"))
            roots.append(join("Applications"))
        }
        return roots
    }

    private static func reserved(home: String) -> Set<String> {
        var set: Set<String> = [
            "/", "/Applications", "/Library", "/Users", "/private", "/private/var",
            "/private/var/db", "/private/var/db/receipts", "/private/var/db/BootCaches",
            "/private/tmp", "/System", "/System/Applications",
            "/Library/Application Support", "/Library/Caches", "/Library/Preferences",
            "/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools",
            "/Library/StartupItems", "/Library/Logs", "/Library/Containers",
        ]
        guard !home.isEmpty else { return set }
        set.insert(home)
        for rel in [
            "Applications", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures",
            "Library",
            "Library/Application Support", "Library/Application Scripts", "Library/Caches",
            "Library/Containers", "Library/Cookies", "Library/Group Containers",
            "Library/HTTPStorages", "Library/LaunchAgents", "Library/Logs",
            "Library/Preferences", "Library/Preferences/ByHost", "Library/Saved Application State",
            "Library/StartupItems", "Library/WebKit",
        ] {
            set.insert(lexicallyClean(home + "/" + rel))
        }
        return set
    }

    func cacheAnchors() -> [String] {
        var roots = Self.cacheChildRoots
        guard !home.isEmpty else { return roots }
        for rel in Self.cacheHomeRoots {
            roots.append(join(rel))
        }
        return roots
    }

    private static func cacheExactTargets(home: String) -> Set<String> {
        var targets = Set(cacheExactExtras)
        guard !home.isEmpty else { return targets }
        for rel in cacheHomeRoots {
            targets.insert(lexicallyClean(home + "/" + rel))
        }
        return targets
    }

    func isCacheProtected(_ path: String) -> Bool {
        let p = normalize(path)
        for root in Self.neverTouchExact where Self.under(p, root) {
            return true
        }
        guard !home.isEmpty else { return false }
        for rel in Self.neverTouchHome where Self.under(p, join(rel)) {
            return true
        }
        for rel in Self.neverTouchHomePrefixes {
            let prefix = join(rel)
            if p == prefix || p.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    func validate(_ path: String) throws {
        let p = normalize(path)
        try validateResolved(p, original: path)

        let resolvedRaw = URL(fileURLWithPath: p).resolvingSymlinksInPath().path
        let resolved = Self.privatize(Self.lexicallyClean(resolvedRaw))
        if resolved == p { return }
        try validateResolved(resolved, original: path)
    }

    private func validateResolved(_ p: String, original: String) throws {
        guard p.hasPrefix("/") else {
            throw CleanerError.pathNotAllowed(original)
        }
        if isCacheProtected(p) {
            throw CleanerError.protectedPath(original)
        }
        if exactCacheTargets.contains(p) {
            return
        }
        for root in cacheAnchors() where p != root && Self.under(p, root) {
            return
        }
        if isProtected(p) {
            throw CleanerError.protectedPath(original)
        }
        if reservedPaths.contains(p) {
            throw CleanerError.pathNotAllowed(original)
        }
        for root in rootAnchors() where p != root && Self.under(p, root) {
            return
        }
        throw CleanerError.pathNotAllowed(original)
    }

    func needsRoot(_ path: String) -> Bool {
        if geteuid() == 0 { return false }
        return !FileManager.default.isWritableFile(atPath: Self.directory(of: normalize(path)))
    }

    func needsFullDiskAccess(_ path: String) -> Bool {
        guard !home.isEmpty else { return false }
        let target = normalize(path)
        for rel in Self.tccProtectedDirs {
            let root = join(rel)
            if target == root || target.hasPrefix(root + "/") {
                return true
            }
        }
        return false
    }

    func hasFullDiskAccess() -> Bool {
        guard !home.isEmpty else { return false }
        let probe = join("Library", "Application Support", "com.apple.TCC", "TCC.db")
        guard let handle = FileHandle(forReadingAtPath: probe) else { return false }
        try? handle.close()
        return true
    }
}
