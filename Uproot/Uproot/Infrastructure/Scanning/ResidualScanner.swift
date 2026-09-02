import Foundation

struct ResidualScanner: ResidualRepository {
    let policy: PathPolicy
    var appGroups: any AppGroupProbe = CodeSignatureGroups()

    static let minNameTokenLength = 3

    struct Rule: Sendable {
        let template: String
        let category: ResidualCategory
        let glob: Bool
        var guarded: Bool = false
    }

    static let rules: [Rule] = [
        Rule(template: "~/Library/Application Support/{id}", category: .support, glob: false),
        Rule(template: "~/Library/Application Support/{name}", category: .support, glob: false),
        Rule(template: "~/Library/Caches/{id}", category: .cache, glob: false),
        Rule(template: "~/Library/Caches/{name}", category: .cache, glob: false),
        Rule(template: "~/Library/Preferences/{id}.plist", category: .preferences, glob: false),
        Rule(template: "~/Library/Preferences/{id}.*", category: .preferences, glob: true, guarded: true),
        Rule(template: "~/Library/Preferences/{group}.plist", category: .preferences, glob: false),
        Rule(template: "~/Library/Preferences/ByHost/{id}.*", category: .preferences, glob: true),
        Rule(template: "~/Library/HTTPStorages/{id}", category: .cache, glob: false),
        Rule(template: "~/Library/HTTPStorages/{id}.binarycookies", category: .cache, glob: false),
        Rule(template: "~/Library/HTTPStorages/{id}.*", category: .cache, glob: true, guarded: true),
        Rule(template: "~/Library/WebKit/{id}", category: .cache, glob: false),
        Rule(template: "~/Library/WebKit/{id}.*", category: .cache, glob: true, guarded: true),
        Rule(template: "~/Library/Cookies/{id}.binarycookies", category: .other, glob: false),
        Rule(template: "~/Library/Logs/{id}", category: .logs, glob: false),
        Rule(template: "~/Library/Logs/{id}.*", category: .logs, glob: true, guarded: true),
        Rule(template: "~/Library/Logs/{name}", category: .logs, glob: false),
        Rule(template: "~/Library/Receipts/{id}.*", category: .other, glob: true, guarded: true),
        Rule(template: "~/Library/Saved Application State/{id}.savedState", category: .other, glob: false),
        Rule(template: "~/Library/Containers/{id}", category: .containers, glob: false),
        Rule(template: "~/Library/Containers/{id}.*", category: .containers, glob: true, guarded: true),
        Rule(template: "~/Library/Group Containers/*{id}*", category: .containers, glob: true),
        Rule(template: "~/Library/Group Containers/{group}", category: .containers, glob: false),
        Rule(template: "~/Library/Application Scripts/{id}", category: .containers, glob: false),
        Rule(template: "~/Library/Application Scripts/{group}", category: .containers, glob: false),
        Rule(template: "~/Library/Application Scripts/{id}.*", category: .containers, glob: true, guarded: true),
        Rule(template: "~/Library/LaunchAgents/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "~/Library/StartupItems/*{name}*", category: .launchAgent, glob: true),
        Rule(template: "/Library/Application Support/{id}", category: .support, glob: false),
        Rule(template: "/Library/Application Support/{name}", category: .support, glob: false),
        Rule(template: "/Library/Caches/{id}", category: .cache, glob: false),
        Rule(template: "/Library/Caches/{name}", category: .cache, glob: false),
        Rule(template: "/Library/Preferences/{id}.plist", category: .preferences, glob: false),
        Rule(template: "/Library/Preferences/{id}.*", category: .preferences, glob: true, guarded: true),
        Rule(template: "/Library/Logs/{id}", category: .logs, glob: false),
        Rule(template: "/Library/Logs/{id}.*", category: .logs, glob: true, guarded: true),
        Rule(template: "/Library/LaunchAgents/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "/Library/LaunchDaemons/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "/Library/PrivilegedHelperTools/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "/private/var/db/receipts/{id}.*", category: .other, glob: true),
        Rule(template: "/private/var/db/BootCaches/{id}*", category: .other, glob: true),
        Rule(template: "/private/tmp/{id}*", category: .other, glob: true),
        Rule(template: "/private/tmp/{name}*", category: .other, glob: true),
    ]

    func scan(app: InstalledApp, ownership: AppOwnership) async throws -> [ResidualFile] {
        var candidates: [String: ResidualCategory] = [:]

        let bundlePath = PathPolicy.lexicallyClean(app.path)
        if DiskMetrics.exists(bundlePath) {
            candidates[bundlePath] = .bundle
        }

        let ids = Self.identifiers(for: app, ownership: ownership)
        let groups = Self.groupIdentifiers(for: app, probe: appGroups, ownership: ownership)
        for rule in Self.rules {
            for path in expand(rule, app: app, ids: ids, groups: groups, ownership: ownership)
            where candidates[path] == nil {
                candidates[path] = rule.category
            }
        }

        let paths = Self.pruneNested(Array(candidates.keys))
        let policy = self.policy

        var files = [ResidualFile?](repeating: nil, count: paths.count)
        try await withThrowingTaskGroup(of: (Int, ResidualFile).self) { group in
            for (index, path) in paths.enumerated() {
                let category = candidates[path] ?? .other
                group.addTask {
                    try Task.checkCancellation()
                    let (size, isDir, _) = DiskMetrics.size(path)
                    var isProtected = policy.isProtected(path)
                    if !isProtected {
                        do { try policy.validate(path) } catch { isProtected = true }
                    }
                    let file = ResidualFile(
                        path: path,
                        category: category,
                        size: size,
                        isDir: isDir,
                        needsRoot: policy.needsRoot(path),
                        protected: isProtected
                    )
                    return (index, file)
                }
            }
            for try await (index, file) in group {
                files[index] = file
            }
        }

        return files.compactMap { $0 }.sorted { lhs, rhs in
            if lhs.category != rhs.category {
                return lhs.category < rhs.category
            }
            return lhs.path < rhs.path
        }
    }

    static func identifiers(for app: InstalledApp, ownership: AppOwnership) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        if !app.bundleID.isEmpty {
            out.append(app.bundleID)
            seen.insert(app.bundleID)
        }
        for identifier in EmbeddedBundles.identifiers(inBundle: PathPolicy.lexicallyClean(app.path)) {
            guard !identifier.isEmpty else { continue }
            guard !ownership.installedIDs.contains(identifier) else { continue }
            guard !ownership.sharedIDs.contains(identifier) else { continue }
            guard seen.insert(identifier).inserted else { continue }
            out.append(identifier)
        }
        return out
    }

    static func groupIdentifiers(
        for app: InstalledApp,
        probe: any AppGroupProbe,
        ownership: AppOwnership
    ) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for group in probe.groups(ofBundle: PathPolicy.lexicallyClean(app.path)) {
            guard !group.isEmpty else { continue }
            guard !ownership.installedIDs.contains(group) else { continue }
            guard !ownership.sharedIDs.contains(group) else { continue }
            guard seen.insert(group).inserted else { continue }
            out.append(group)
        }
        return out
    }

    static func claimedByOtherApp(_ name: String, ownID: String, installed: Set<String>) -> Bool {
        for other in installed where other != ownID && !other.isEmpty {
            if name == other || name.hasPrefix(other + ".") {
                return true
            }
        }
        return false
    }

    private func expand(
        _ rule: Rule,
        app: InstalledApp,
        ids: [String],
        groups: [String],
        ownership: AppOwnership
    ) -> [String] {
        if rule.guarded, ownership.installedIDs.isEmpty {
            return []
        }
        var out: [String] = []
        for token in tokens(rule, app: app, ids: ids, groups: groups) {
            let raw = rule.template
                .replacingOccurrences(of: "{id}", with: token)
                .replacingOccurrences(of: "{name}", with: token)
                .replacingOccurrences(of: "{group}", with: token)
            let path = policy.expand(raw)
            if rule.glob {
                for match in Globber.glob(path) {
                    if rule.guarded, Self.claimedByOtherApp(
                        (match as NSString).lastPathComponent,
                        ownID: app.bundleID,
                        installed: ownership.installedIDs
                    ) {
                        continue
                    }
                    out.append(match)
                }
            } else if DiskMetrics.exists(path) {
                out.append(PathPolicy.lexicallyClean(path))
            }
        }
        return out
    }

    private func tokens(_ rule: Rule, app: InstalledApp, ids: [String], groups: [String]) -> [String] {
        if rule.template.contains("{group}") {
            return groups.map { Self.escapeToken($0, glob: rule.glob) }
        }
        let usesID = rule.template.contains("{id}")
        let usesName = rule.template.contains("{name}")
        var out: [String] = []
        if usesID {
            for identifier in ids {
                out.append(Self.escapeToken(identifier, glob: rule.glob))
            }
        }
        if usesName {
            let name = app.name.trimmingCharacters(in: .whitespaces)
            if name.unicodeScalars.count >= Self.minNameTokenLength {
                out.append(Self.escapeToken(name, glob: rule.glob))
            }
        }
        return out
    }

    static func escapeToken(_ value: String, glob: Bool) -> String {
        glob ? Globber.escape(value) : value
    }

    static func pruneNested(_ paths: [String]) -> [String] {
        let sorted = paths.sorted { lhs, rhs in
            if lhs.utf8.count != rhs.utf8.count {
                return lhs.utf8.count < rhs.utf8.count
            }
            return lhs < rhs
        }
        var kept: [String] = []
        for path in sorted {
            let nested = kept.contains { path.hasPrefix($0 + "/") }
            if !nested {
                kept.append(path)
            }
        }
        return kept
    }
}
