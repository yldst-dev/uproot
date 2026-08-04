import Foundation

actor AppCatalog: AppRepository {
    let policy: PathPolicy
    let roots: [String]
    let useSpotlight: Bool
    let protection: any SystemProtectionProbe

    static let maxSearchDepth = 3

    private var byPath: [String: InstalledApp] = [:]
    private var byID: [String: InstalledApp] = [:]

    init(
        policy: PathPolicy,
        roots: [String]? = nil,
        useSpotlight: Bool = true,
        protection: any SystemProtectionProbe = FileSystemProtectionProbe()
    ) {
        self.policy = policy
        self.protection = protection
        if let roots {
            self.roots = roots
        } else {
            var defaults = ["/Applications", "/System/Applications"]
            if !policy.home.isEmpty {
                defaults.append(policy.join("Applications"))
            }
            self.roots = defaults
        }
        self.useSpotlight = useSpotlight
    }

    func list() async throws -> [InstalledApp] {
        var paths: [String] = []
        if useSpotlight {
            paths = await SpotlightAppQuery.bundlePaths(inRoots: roots)
            paths = paths.filter(withinRoots)
        }
        if paths.isEmpty {
            paths = walkRoots()
        }

        let policy = self.policy
        var loaded = [InstalledApp?](repeating: nil, count: paths.count)
        await withTaskGroup(of: (Int, InstalledApp?).self) { group in
            for (index, path) in paths.enumerated() {
                group.addTask {
                    (index, Self.load(path: path, policy: policy))
                }
            }
            for await (index, app) in group {
                loaded[index] = app
            }
        }

        var result: [InstalledApp] = []
        for app in loaded {
            guard let app, !app.bundleID.isEmpty else { continue }
            if SystemPolicy.isUndeletableApp(appPath: app.path, protection: protection) { continue }
            result.append(app)
        }
        result.sort { $0.name.lowercased() < $1.name.lowercased() }

        byPath = Dictionary(result.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        byID = Dictionary(result.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        return result
    }

    func findByPath(_ path: String) async throws -> InstalledApp {
        let clean = PathPolicy.lexicallyClean(policy.expand(path))
        if let app = byPath[clean] {
            return app
        }
        guard withinRoots(clean) else {
            throw CleanerError.pathNotAllowed(path)
        }
        guard let loaded = Self.load(path: clean, policy: policy), !loaded.bundleID.isEmpty else {
            throw CleanerError.appNotFound(path)
        }
        if SystemPolicy.isUndeletableApp(appPath: loaded.path, protection: protection) {
            throw CleanerError.protectedPath(path)
        }
        byPath[loaded.path] = loaded
        byID[loaded.bundleID] = loaded
        return loaded
    }

    func findByBundleID(_ bundleID: String) async throws -> InstalledApp {
        if let app = byID[bundleID] {
            return app
        }
        _ = try await list()
        guard let app = byID[bundleID] else {
            throw CleanerError.appNotFound(bundleID)
        }
        return app
    }

    private func withinRoots(_ path: String) -> Bool {
        roots.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    static func load(path: String, policy: PathPolicy) -> InstalledApp? {
        guard let info = try? InfoPlistParser.parseBundle(appPath: path) else {
            return nil
        }
        let (size, _, _) = DiskMetrics.size(path)
        let icon = info.iconFile.isEmpty ? info.iconName : info.iconFile
        return InstalledApp(
            name: info.name,
            bundleID: info.identifier,
            path: path,
            size: size,
            iconFile: icon,
            installedAt: DiskMetrics.createdAt(path)
        )
    }

    private func walkRoots() -> [String] {
        var found: [String] = []
        for root in roots {
            found.append(contentsOf: Self.collectBundles(in: root, depth: 0))
        }
        return found
    }

    static func collectBundles(in directory: String, depth: Int) -> [String] {
        guard depth <= maxSearchDepth else { return [] }
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
            return []
        }
        var found: [String] = []
        for name in entries.sorted() {
            if name.hasPrefix(".") { continue }
            let full = directory + "/" + name
            if name.hasSuffix(".app") {
                found.append(full)
                continue
            }
            guard DiskMetrics.isDirectory(full) else { continue }
            found.append(contentsOf: collectBundles(in: full, depth: depth + 1))
        }
        return found
    }
}
