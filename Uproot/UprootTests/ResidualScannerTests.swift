import Foundation
import Testing
@testable import Uproot

@Suite struct ResidualScannerTests {
    private func index(_ files: [ResidualFile]) -> [String: ResidualFile] {
        Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    @Test func scanFindsResidualsByBundleIDAndName() async throws {
        let temp = try TempHome()
        let home = temp.home
        let app = InstalledApp(
            name: "Example",
            bundleID: "com.example.app",
            path: home + "/Applications/Example.app",
            size: 0,
            iconFile: "",
            installedAt: nil
        )

        try mkdir(app.path)
        try touch(home + "/Library/Caches/com.example.app/blob", size: 500)
        try mkdir(home + "/Library/Application Support/Example")
        try touch(home + "/Library/Preferences/com.example.app.plist", size: 40)
        try touch(home + "/Library/Preferences/ByHost/com.example.app.ABC123.plist", size: 20)
        try mkdir(home + "/Library/Containers/com.example.app")
        try mkdir(home + "/Library/Group Containers/TEAM123.com.example.app")
        try touch(home + "/Library/LaunchAgents/com.example.app.helper.plist", size: 10)
        try touch(home + "/Library/Saved Application State/com.example.app.savedState/data", size: 5)
        try touch(home + "/Library/Logs/Example/run.log", size: 30)
        try touch(home + "/Library/Caches/com.other.app/blob", size: 900)

        let files = try await ResidualScanner(policy: temp.policy).scan(app: app)
        let found = index(files)

        let expected: [String: ResidualCategory] = [
            app.path: .bundle,
            home + "/Library/Caches/com.example.app": .cache,
            home + "/Library/Application Support/Example": .support,
            home + "/Library/Preferences/com.example.app.plist": .preferences,
            home + "/Library/Preferences/ByHost/com.example.app.ABC123.plist": .preferences,
            home + "/Library/Containers/com.example.app": .containers,
            home + "/Library/Group Containers/TEAM123.com.example.app": .containers,
            home + "/Library/LaunchAgents/com.example.app.helper.plist": .launchAgent,
            home + "/Library/Saved Application State/com.example.app.savedState": .other,
            home + "/Library/Logs/Example": .logs,
        ]
        for (path, category) in expected {
            guard let file = found[path] else {
                Issue.record("missing \(path)")
                continue
            }
            #expect(file.category == category, "\(path) category")
            #expect(!file.protected, "\(path) should not be protected")
        }

        #expect(found[home + "/Library/Caches/com.other.app"] == nil, "unrelated bundle id matched")

        let cache = try #require(found[home + "/Library/Caches/com.example.app"])
        #expect(cache.size == allocatedSize(home + "/Library/Caches/com.example.app/blob"))
        #expect(cache.size >= 500)
        #expect(cache.isDir)
    }

    @Test func scanSkipsShortAppNames() async throws {
        let temp = try TempHome()
        let app = InstalledApp(
            name: "Go",
            bundleID: "com.example.go",
            path: temp.home + "/Applications/Go.app",
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        try mkdir(temp.home + "/Library/Caches/Go")

        let files = try await ResidualScanner(policy: temp.policy).scan(app: app)
        #expect(index(files)[temp.home + "/Library/Caches/Go"] == nil,
                "two-letter app name should not be used as a match token")
    }

    @Test func scanPrunesNestedPaths() {
        let kept = ResidualScanner.pruneNested(["/a/b", "/a/b/c", "/a/b/c/d", "/a/bc"])
        #expect(kept.count == 2)
        #expect(Set(kept) == ["/a/b", "/a/bc"])
    }

    @Test func scanMarksSystemPathAsProtected() async throws {
        let temp = try TempHome()
        let app = InstalledApp(
            name: "Mail",
            bundleID: "com.apple.mail",
            path: "/System/Applications/Mail.app",
            size: 0,
            iconFile: "",
            installedAt: nil
        )

        let files = try await ResidualScanner(policy: temp.policy).scan(app: app)
        for file in files where file.path == "/System/Applications/Mail.app" {
            #expect(file.protected, "system app bundle must be marked protected")
        }
    }

    @Test func escapeGlob() {
        #expect(ResidualScanner.escapeToken("com.a*b[c]", glob: true) == #"com.a\*b\[c]"#)
        #expect(ResidualScanner.escapeToken("com.a*b", glob: false) == "com.a*b")
    }

    @Test func globMatchesEscapedPatterns() throws {
        let temp = try TempHome()
        try mkdir(temp.home + "/Library/LaunchAgents")
        try touch(temp.home + "/Library/LaunchAgents/com.example.app.helper.plist")
        try touch(temp.home + "/Library/LaunchAgents/other.plist")

        let matches = Globber.glob(temp.home + "/Library/LaunchAgents/*" + Globber.escape("com.example.app") + "*")
        #expect(matches == [temp.home + "/Library/LaunchAgents/com.example.app.helper.plist"])
    }
}
