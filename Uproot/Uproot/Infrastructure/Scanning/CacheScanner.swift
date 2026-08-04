import Foundation

struct CacheScanner: CacheRepository {
    let policy: PathPolicy
    let now: @Sendable () -> Date

    init(policy: PathPolicy, now: @escaping @Sendable () -> Date = { Date() }) {
        self.policy = policy
        self.now = now
    }

    static let staleAfter: TimeInterval = 30 * 24 * 60 * 60

    struct Rule: Sendable {
        let pattern: String
        let category: CacheCategory
        let safety: SafetyLevel
        let description: String
        var children: Bool = false
        var minAge: TimeInterval = 0
        var skipApple: Bool = false
        var suffix: String = ""
    }

    static let rules: [Rule] = [
        Rule(pattern: "~/Library/Developer/Xcode/DerivedData", category: .developer, safety: .safe, description: String(localized: "Xcode build artifacts, rebuilt on the next build"), children: true),
        Rule(pattern: "~/Library/Developer/Xcode/iOS DeviceSupport", category: .developer, safety: .safe, description: String(localized: "Debug symbols for devices you attached once"), children: true),
        Rule(pattern: "~/Library/Developer/CoreSimulator/Caches", category: .developer, safety: .safe, description: String(localized: "Simulator runtime caches")),
        Rule(pattern: "~/Library/Caches/com.apple.dt.Xcode", category: .developer, safety: .safe, description: String(localized: "Xcode index and download cache")),
        Rule(pattern: "~/Library/Caches/org.swift.swiftpm", category: .developer, safety: .safe, description: String(localized: "Swift Package Manager downloads")),
        Rule(pattern: "~/Library/Caches/CocoaPods", category: .developer, safety: .safe, description: String(localized: "CocoaPods pod downloads")),
        Rule(pattern: "~/Library/Caches/Homebrew", category: .developer, safety: .safe, description: String(localized: "Homebrew bottle downloads")),
        Rule(pattern: "~/Library/Caches/go-build", category: .developer, safety: .safe, description: String(localized: "Go build cache, rebuilt on the next build")),
        Rule(pattern: "~/Library/Caches/pip", category: .developer, safety: .safe, description: String(localized: "pip wheel downloads")),
        Rule(pattern: "~/.npm/_cacache", category: .developer, safety: .safe, description: String(localized: "npm package cache")),
        Rule(pattern: "~/.yarn/cache", category: .developer, safety: .safe, description: String(localized: "Yarn package cache")),
        Rule(pattern: "~/.pnpm-store", category: .developer, safety: .safe, description: String(localized: "pnpm content addressable store")),
        Rule(pattern: "~/.cargo/registry/cache", category: .developer, safety: .safe, description: String(localized: "Cargo crate downloads")),
        Rule(pattern: "~/.gradle/caches", category: .developer, safety: .safe, description: String(localized: "Gradle dependency cache")),
        Rule(pattern: "~/.m2/repository", category: .developer, safety: .safe, description: String(localized: "Maven local repository, re-downloaded on demand")),
        Rule(pattern: "~/.nuget/packages", category: .developer, safety: .safe, description: String(localized: "NuGet package cache")),
        Rule(pattern: "~/.pub-cache", category: .developer, safety: .safe, description: String(localized: "Dart and Flutter package cache")),
        Rule(pattern: "~/.cache/JetBrains", category: .developer, safety: .safe, description: String(localized: "JetBrains IDE indexes")),
        Rule(pattern: "~/Library/Caches/com.google.Chrome", category: .browser, safety: .safe, description: String(localized: "Chrome web cache")),
        Rule(pattern: "~/Library/Caches/com.google.Chrome.helper", category: .browser, safety: .safe, description: String(localized: "Chrome helper cache")),
        Rule(pattern: "~/Library/Caches/org.mozilla.firefox", category: .browser, safety: .safe, description: String(localized: "Firefox web cache")),
        Rule(pattern: "~/Library/Caches/com.brave.Browser", category: .browser, safety: .safe, description: String(localized: "Brave web cache")),
        Rule(pattern: "~/Library/Caches/com.microsoft.edgemac", category: .browser, safety: .safe, description: String(localized: "Edge web cache")),
        Rule(pattern: "~/Library/Caches/com.operasoftware.Opera", category: .browser, safety: .safe, description: String(localized: "Opera web cache")),
        Rule(pattern: "~/Library/Caches/company.thebrowser.Browser", category: .browser, safety: .safe, description: String(localized: "Arc web cache")),
        Rule(pattern: "~/Library/Caches/com.vivaldi.Vivaldi", category: .browser, safety: .safe, description: String(localized: "Vivaldi web cache")),
        Rule(pattern: "~/Library/Logs/DiagnosticReports", category: .crashReports, safety: .safe, description: String(localized: "Crash report from an app that quit unexpectedly"), children: true),
        Rule(pattern: "/Library/Logs/DiagnosticReports", category: .crashReports, safety: .safe, description: String(localized: "System wide crash report"), children: true),
        Rule(pattern: "~/Library/Caches/TemporaryItems", category: .tempFiles, safety: .safe, description: String(localized: "Scratch files apps forgot to clean up")),
        Rule(pattern: "/private/var/tmp", category: .tempFiles, safety: .safe, description: String(localized: "Temporary file untouched for a day or more"), children: true, minAge: 24 * 60 * 60),
        Rule(pattern: "/private/tmp", category: .tempFiles, safety: .safe, description: String(localized: "Temporary file untouched for a day or more"), children: true, minAge: 24 * 60 * 60),
        Rule(pattern: "/private/var/log", category: .logs, safety: .safe, description: String(localized: "Rotated system log"), children: true, suffix: ".gz"),
        Rule(pattern: "/private/var/log/asl", category: .logs, safety: .safe, description: String(localized: "Archived Apple System Log"), children: true, suffix: ".asl"),
        Rule(pattern: "~/Library/Logs", category: .logs, safety: .safe, description: String(localized: "App log untouched for over a month"), children: true, minAge: staleAfter),
        Rule(pattern: "/Library/Logs", category: .logs, safety: .safe, description: String(localized: "System log untouched for over a month"), children: true, minAge: staleAfter, skipApple: true),
        Rule(pattern: "~/Library/Mail/V*/*/Attachments", category: .mailAttachments, safety: .caution, description: String(localized: "Downloaded mail attachments, re-fetched from the server when opened")),
        Rule(pattern: "~/Library/Application Support/Adobe/Common/Media Cache Files", category: .misc, safety: .caution, description: String(localized: "Adobe media cache, rebuilt while scrubbing a timeline")),
        Rule(pattern: "~/Library/Application Support/Adobe/Common/Media Cache", category: .misc, safety: .caution, description: String(localized: "Adobe media cache index")),
        Rule(pattern: "~/Library/Group Containers/*.Office/OfficeFileCache", category: .misc, safety: .caution, description: String(localized: "Office document cache, unsynced edits are lost")),
        Rule(pattern: "~/Library/Containers/com.docker.docker/Data/vms", category: .misc, safety: .caution, description: String(localized: "Docker virtual machine disk, containers and images are lost")),
        Rule(pattern: "~/Library/Application Support/com.apple.wallpaper", category: .misc, safety: .caution, description: String(localized: "Copies of every wallpaper ever set, macOS never prunes these")),
        Rule(pattern: "/.Spotlight-V100", category: .systemCache, safety: .risky, description: String(localized: "Spotlight index, reindexing takes 30 minutes to 2 hours")),
        Rule(pattern: "/Library/Caches/com.apple.ATS", category: .systemCache, safety: .risky, description: String(localized: "Font cache, needs a restart afterwards")),
        Rule(pattern: "~/Library/Caches/com.apple.ATS", category: .systemCache, safety: .risky, description: String(localized: "Font cache, needs a restart afterwards")),
    ]

    func scan(installed: Set<String>, emit: (@Sendable (CacheGroup) -> Void)?) async throws -> CacheReport {
        let scanner = self
        var ruleEntries = [[CacheEntry]](repeating: [], count: Self.rules.count)
        try await withThrowingTaskGroup(of: (Int, [CacheEntry]).self) { group in
            for (index, rule) in Self.rules.enumerated() {
                group.addTask {
                    try Task.checkCancellation()
                    return (index, scanner.apply(rule))
                }
            }
            for try await (index, entries) in group {
                ruleEntries[index] = entries
            }
        }

        var claimed = Set<String>()
        var buckets: [CacheCategory: [CacheEntry]] = [:]
        func collect(_ entries: [CacheEntry]) {
            for entry in entries where !claimed.contains(entry.path) {
                claimed.insert(entry.path)
                buckets[entry.category, default: []].append(entry)
            }
        }

        for entries in ruleEntries {
            collect(entries)
        }
        collect(userCaches(installed: installed, claimed: claimed))
        collect(systemCaches(claimed: claimed))

        var report = CacheReport()
        for category in CacheCategory.scanOrder {
            guard var entries = buckets[category], !entries.isEmpty else { continue }
            entries.sort { $0.size > $1.size }

            var bucket = CacheGroup(category: category, label: category.label, totalSize: 0, entries: entries)
            for entry in entries {
                bucket.totalSize += entry.size
                report.totalSize += entry.size
                switch entry.safety {
                case .safe:
                    report.safeSize += entry.size
                case .caution:
                    report.cautionSize += entry.size
                case .risky:
                    report.riskySize += entry.size
                }
            }
            report.groups.append(bucket)
            emit?(bucket)
        }
        return report
    }

    func apply(_ rule: Rule) -> [CacheEntry] {
        var entries: [CacheEntry] = []
        for match in Globber.glob(policy.expand(rule.pattern)) {
            if !rule.children {
                if let entry = entry(match, rule) {
                    entries.append(entry)
                }
                continue
            }
            guard let children = try? FileManager.default.contentsOfDirectory(atPath: match) else {
                continue
            }
            for child in children.sorted() {
                if child.hasPrefix(".") { continue }
                if !rule.suffix.isEmpty, !child.hasSuffix(rule.suffix) { continue }
                if rule.skipApple, child.hasPrefix("com.apple.") { continue }
                if let entry = entry(match + "/" + child, rule) {
                    entries.append(entry)
                }
            }
        }
        return entries
    }

    private func entry(_ path: String, _ rule: Rule) -> CacheEntry? {
        let clean = policy.normalize(path)
        if policy.isCacheProtected(clean) { return nil }
        guard DiskMetrics.exists(clean) else { return nil }

        let (size, isDir, access) = DiskMetrics.measure(clean)
        let age = access.map { now().timeIntervalSince($0) } ?? .greatestFiniteMagnitude
        if rule.minAge > 0, age < rule.minAge { return nil }
        if size == 0, !isDir { return nil }

        return CacheEntry(
            path: clean,
            category: rule.category,
            safety: rule.safety,
            size: size,
            isDir: isDir,
            description: rule.description,
            lastAccess: access,
            stale: age >= Self.staleAfter
        )
    }

    func userCaches(installed: Set<String>, claimed: Set<String>) -> [CacheEntry] {
        let root = policy.expand("~/Library/Caches")
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: root) else {
            return []
        }

        var entries: [CacheEntry] = []
        for name in children.sorted() {
            if name.hasPrefix(".") || name.hasPrefix("com.apple.") { continue }
            let path = policy.normalize(root + "/" + name)
            if claimed.contains(path) || policy.isCacheProtected(path) { continue }

            let (size, isDir, access) = DiskMetrics.measure(path)
            if size == 0, !isDir { continue }

            let orphan = Self.isBundleIDLike(name) && !installed.contains(name)
            let description = orphan
                ? String(localized: "Left behind by an app that is no longer installed")
                : String(localized: "Cache for \(name), rebuilt when the app runs")
            let age = access.map { now().timeIntervalSince($0) } ?? .greatestFiniteMagnitude

            entries.append(CacheEntry(
                path: path,
                category: .userCache,
                safety: .safe,
                size: size,
                isDir: isDir,
                description: description,
                lastAccess: access,
                orphan: orphan,
                stale: age >= Self.staleAfter
            ))
        }
        return entries
    }

    func systemCaches(claimed: Set<String>) -> [CacheEntry] {
        let root = "/Library/Caches"
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: root) else {
            return []
        }

        var entries: [CacheEntry] = []
        for name in children.sorted() {
            guard name.hasPrefix("com.apple.") else { continue }
            let path = policy.normalize(root + "/" + name)
            if claimed.contains(path) || policy.isCacheProtected(path) { continue }

            let (size, isDir, access) = DiskMetrics.measure(path)
            if size == 0 { continue }
            let age = access.map { now().timeIntervalSince($0) } ?? .greatestFiniteMagnitude

            entries.append(CacheEntry(
                path: path,
                category: .systemCache,
                safety: .risky,
                size: size,
                isDir: isDir,
                description: String(localized: "Apple system cache, macOS rebuilds it but behaviour may change until it does"),
                lastAccess: access,
                stale: age >= Self.staleAfter
            ))
        }
        return entries
    }

    static func isBundleIDLike(_ name: String) -> Bool {
        let pattern = /^[A-Za-z0-9-]+(\.[A-Za-z0-9-_]+){2,}$/
        return (try? pattern.wholeMatch(in: name)) != nil
    }
}
