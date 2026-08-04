import Foundation

struct ResidualScanner: ResidualRepository {
    let policy: PathPolicy

    static let minNameTokenLength = 3

    struct Rule: Sendable {
        let template: String
        let category: ResidualCategory
        let glob: Bool
    }

    static let rules: [Rule] = [
        Rule(template: "~/Library/Application Support/{id}", category: .support, glob: false),
        Rule(template: "~/Library/Application Support/{name}", category: .support, glob: false),
        Rule(template: "~/Library/Caches/{id}", category: .cache, glob: false),
        Rule(template: "~/Library/Caches/{name}", category: .cache, glob: false),
        Rule(template: "~/Library/Preferences/{id}.plist", category: .preferences, glob: false),
        Rule(template: "~/Library/Preferences/ByHost/{id}.*", category: .preferences, glob: true),
        Rule(template: "~/Library/HTTPStorages/{id}", category: .cache, glob: false),
        Rule(template: "~/Library/HTTPStorages/{id}.binarycookies", category: .cache, glob: false),
        Rule(template: "~/Library/WebKit/{id}", category: .cache, glob: false),
        Rule(template: "~/Library/Cookies/{id}.binarycookies", category: .other, glob: false),
        Rule(template: "~/Library/Logs/{id}", category: .logs, glob: false),
        Rule(template: "~/Library/Logs/{name}", category: .logs, glob: false),
        Rule(template: "~/Library/Saved Application State/{id}.savedState", category: .other, glob: false),
        Rule(template: "~/Library/Containers/{id}", category: .containers, glob: false),
        Rule(template: "~/Library/Group Containers/*{id}*", category: .containers, glob: true),
        Rule(template: "~/Library/Application Scripts/{id}", category: .containers, glob: false),
        Rule(template: "~/Library/LaunchAgents/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "~/Library/StartupItems/*{name}*", category: .launchAgent, glob: true),
        Rule(template: "/Library/Application Support/{id}", category: .support, glob: false),
        Rule(template: "/Library/Application Support/{name}", category: .support, glob: false),
        Rule(template: "/Library/Caches/{id}", category: .cache, glob: false),
        Rule(template: "/Library/Caches/{name}", category: .cache, glob: false),
        Rule(template: "/Library/Preferences/{id}.plist", category: .preferences, glob: false),
        Rule(template: "/Library/Logs/{id}", category: .logs, glob: false),
        Rule(template: "/Library/LaunchAgents/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "/Library/LaunchDaemons/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "/Library/PrivilegedHelperTools/*{id}*", category: .launchAgent, glob: true),
        Rule(template: "/private/var/db/receipts/{id}.*", category: .other, glob: true),
        Rule(template: "/private/var/db/BootCaches/{id}*", category: .other, glob: true),
        Rule(template: "/private/tmp/{id}*", category: .other, glob: true),
        Rule(template: "/private/tmp/{name}*", category: .other, glob: true),
    ]

    func scan(app: InstalledApp) async throws -> [ResidualFile] {
        var candidates: [String: ResidualCategory] = [:]

        let bundlePath = PathPolicy.lexicallyClean(app.path)
        if DiskMetrics.exists(bundlePath) {
            candidates[bundlePath] = .bundle
        }

        for rule in Self.rules {
            for path in expand(rule, app: app) where candidates[path] == nil {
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

    private func expand(_ rule: Rule, app: InstalledApp) -> [String] {
        var out: [String] = []
        for token in tokens(rule, app: app) {
            let raw = rule.template
                .replacingOccurrences(of: "{id}", with: token)
                .replacingOccurrences(of: "{name}", with: token)
            let path = policy.expand(raw)
            if rule.glob {
                out.append(contentsOf: Globber.glob(path))
            } else if DiskMetrics.exists(path) {
                out.append(PathPolicy.lexicallyClean(path))
            }
        }
        return out
    }

    private func tokens(_ rule: Rule, app: InstalledApp) -> [String] {
        let usesID = rule.template.contains("{id}")
        let usesName = rule.template.contains("{name}")
        var out: [String] = []
        if usesID, !app.bundleID.isEmpty {
            out.append(Self.escapeToken(app.bundleID, glob: rule.glob))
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
