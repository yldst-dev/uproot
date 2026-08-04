import Foundation
import Synchronization
import Testing
@testable import Uproot

@Suite struct CacheScannerTests {
    private func collectEntries(_ report: CacheReport) -> [String: CacheEntry] {
        var out: [String: CacheEntry] = [:]
        for group in report.groups {
            for entry in group.entries {
                out[entry.path] = entry
            }
        }
        return out
    }

    @Test func classifiesAndDetectsOrphans() async throws {
        let temp = try TempHome()
        let caches = temp.home + "/Library/Caches"

        try touch(caches + "/go-build/blob", size: 3000)
        try touch(caches + "/com.google.Chrome/blob", size: 2000)
        try touch(caches + "/com.example.installed/blob", size: 1000)
        try touch(caches + "/com.example.removed/blob", size: 500)
        try touch(caches + "/PlainName/blob", size: 400)
        try touch(caches + "/CloudKit/blob", size: 900)
        try touch(caches + "/com.apple.LaunchServices-231.csstore", size: 900)
        try touch(caches + "/com.apple.SomethingElse/blob", size: 700)
        try touch(caches + "/com.apple.ATS/blob", size: 600)

        let scanner = CacheScanner(policy: temp.policy)
        let report = try await scanner.scan(installed: ["com.example.installed"], emit: nil)
        let entries = collectEntries(report)

        let developer = try #require(entries[caches + "/go-build"])
        #expect(developer.category == .developer)
        #expect(developer.safety == .safe)

        let browser = try #require(entries[caches + "/com.google.Chrome"])
        #expect(browser.category == .browser)

        let fonts = try #require(entries[caches + "/com.apple.ATS"])
        #expect(fonts.safety == .risky)

        let installed = try #require(entries[caches + "/com.example.installed"])
        #expect(!installed.orphan, "an installed app must not be reported as an orphan")

        let removed = try #require(entries[caches + "/com.example.removed"])
        #expect(removed.orphan)
        #expect(removed.safety == .safe)

        let plain = try #require(entries[caches + "/PlainName"])
        #expect(!plain.orphan, "a folder that is not a bundle id must not be called an orphan")

        for blocked in [
            caches + "/CloudKit",
            caches + "/com.apple.LaunchServices-231.csstore",
        ] {
            #expect(entries[blocked] == nil, "\(blocked) must never be offered for deletion")
        }
        #expect(entries[caches + "/com.apple.SomethingElse"] == nil,
                "generic com.apple caches under the home must not be enumerated")
    }

    @Test func skipsFreshLogs() async throws {
        let temp = try TempHome()
        let logs = temp.home + "/Library/Logs"

        try touch(logs + "/FreshApp/run.log", size: 100)
        try touch(logs + "/OldApp/run.log", size: 200)

        let past = Date().addingTimeInterval(-90 * 24 * 60 * 60)
        try setTimes(logs + "/OldApp/run.log", to: past)
        try setTimes(logs + "/OldApp", to: past)

        let report = try await CacheScanner(policy: temp.policy).scan(installed: [], emit: nil)
        let entries = collectEntries(report)

        #expect(entries[logs + "/FreshApp"] == nil, "a log touched today must not be offered")
        let stale = try #require(entries[logs + "/OldApp"], "a log older than a month should be offered")
        #expect(stale.stale)
        #expect(stale.category == .logs)
    }

    @Test func emitsEachCategoryOnce() async throws {
        let temp = try TempHome()
        try touch(temp.home + "/Library/Caches/Homebrew/blob", size: 100)
        try touch(temp.home + "/Library/Caches/com.example.app/blob", size: 100)

        let seen = Mutex<[CacheCategory]>([])
        let report = try await CacheScanner(policy: temp.policy).scan(installed: []) { group in
            seen.withLock { $0.append(group.category) }
        }

        #expect(seen.withLock { $0.count } == report.groups.count)
        #expect(report.totalSize == report.safeSize + report.cautionSize + report.riskySize)
        for group in report.groups {
            var sum: Int64 = 0
            for entry in group.entries {
                sum += entry.size
                #expect(!temp.policy.isCacheProtected(entry.path), "protected path leaked: \(entry.path)")
            }
            #expect(sum == group.totalSize, "\(group.category) total")
        }
    }

    @Test func sortsBySizeDescending() async throws {
        let temp = try TempHome()
        let caches = temp.home + "/Library/Caches"
        try touch(caches + "/small/blob", size: 100)
        try touch(caches + "/large/blob", size: 9000)
        try touch(caches + "/medium/blob", size: 3000)

        let report = try await CacheScanner(policy: temp.policy).scan(installed: [], emit: nil)
        for group in report.groups {
            for index in 1..<max(group.entries.count, 1) {
                #expect(group.entries[index - 1].size >= group.entries[index].size,
                        "\(group.category) is not sorted by size")
            }
        }
    }

    @Test func bundleIDPattern() {
        #expect(CacheScanner.isBundleIDLike("com.example.app"))
        #expect(CacheScanner.isBundleIDLike("org.mozilla.firefox"))
        #expect(!CacheScanner.isBundleIDLike("PlainName"))
        #expect(!CacheScanner.isBundleIDLike("com.example"))
    }
}
