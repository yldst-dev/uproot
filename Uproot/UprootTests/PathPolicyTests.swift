import Foundation
import Testing
@testable import Uproot

@Suite struct PathPolicyTests {
    @Test func normalizeResolvesPrivateAliases() throws {
        let temp = try TempHome()
        let policy = temp.policy
        let cases: [String: String] = [
            "/tmp/foo": "/private/tmp/foo",
            "/var/db/x": "/private/var/db/x",
            "/etc/hosts": "/private/etc/hosts",
            "/private/tmp": "/private/tmp",
            "~/Library": temp.home + "/Library",
            "/Applications/A.app/": "/Applications/A.app",
        ]
        for (input, want) in cases {
            #expect(policy.normalize(input) == want, "Normalize(\(input))")
        }
    }

    @Test func validateRejectsProtectedAndReserved() throws {
        let temp = try TempHome()
        let policy = temp.policy
        let rejected = [
            "/System/Applications/Mail.app",
            "/usr/bin/env",
            "/bin/sh",
            "/Library/Apple/System",
            "/",
            "/Library",
            "/Library/Caches",
            "/Applications",
            temp.home,
            temp.home + "/Library",
            temp.home + "/Library/Caches",
            temp.home + "/Documents",
            "/Users/someone-else/Library/Caches/com.example",
            "relative/path",
        ]
        for path in rejected {
            #expect(throws: (any Error).self, "Validate(\(path)) should fail") {
                try policy.validate(path)
            }
        }

        let accepted = [
            temp.home + "/Library/Caches/com.example.app",
            temp.home + "/Library/Application Support/Example",
            "/Applications/Example.app",
            "/Library/Caches/com.example.app",
            "/private/var/db/receipts/com.example.app.bom",
            "/tmp/com.example.app",
        ]
        for path in accepted {
            #expect(throws: Never.self, "Validate(\(path)) should pass") {
                try policy.validate(path)
            }
        }
    }

    @Test func validateReportsProtectedSentinel() throws {
        let temp = try TempHome()
        do {
            try temp.policy.validate("/System/Applications/Mail.app")
            Issue.record("expected protectedPath error")
        } catch let error as CleanerError {
            #expect(error.isProtected)
        }
        do {
            try temp.policy.validate("/Users/someone-else/Library/Caches/x")
            Issue.record("expected pathNotAllowed error")
        } catch let error as CleanerError {
            #expect(error.isPathNotAllowed)
        }
    }

    @Test func abbreviate() throws {
        let temp = try TempHome()
        let policy = temp.policy
        #expect(policy.abbreviate(temp.home + "/Library/Caches") == "~/Library/Caches")
        #expect(policy.abbreviate("/Library/Caches") == "/Library/Caches")
        #expect(policy.abbreviate(temp.home + "extra") == temp.home + "extra")
    }

    @Test func sizeCountsDirectoryContents() throws {
        let temp = try TempHome()
        let dir = temp.home + "/measured"
        try mkdir(dir + "/nested")
        try touch(dir + "/a", size: 100)
        try touch(dir + "/nested/b", size: 250)

        let expected = allocatedSize(dir + "/a") + allocatedSize(dir + "/nested/b")
        let (size, isDir, exists) = DiskMetrics.size(dir)
        #expect(exists)
        #expect(isDir)
        #expect(size == expected)
        #expect(size >= 350)

        let (fileSize, fileIsDir, fileExists) = DiskMetrics.size(dir + "/a")
        #expect(fileExists)
        #expect(!fileIsDir)
        #expect(fileSize == allocatedSize(dir + "/a"))
        #expect(fileSize >= 100)
    }

    @Test func createdAt() throws {
        let temp = try TempHome()
        let target = temp.home + "/Example.app"
        try mkdir(target)

        let created = try #require(DiskMetrics.createdAt(target))
        #expect(abs(created.timeIntervalSinceNow) < 60)
        #expect(DiskMetrics.createdAt(temp.home + "/missing") == nil)
    }

    @Test func inspectRejectsProtected() throws {
        let temp = try TempHome()
        do {
            _ = try FileInspector(policy: temp.policy).inspect("/System/Library/Fonts")
            Issue.record("expected protectedPath error")
        } catch let error as CleanerError {
            #expect(error.isProtected)
        }
    }

    @Test func inspectClassifiesCategory() throws {
        let temp = try TempHome()
        try mkdir(temp.home + "/Library/Caches/com.example.app")
        let file = try FileInspector(policy: temp.policy).inspect("~/Library/Caches/com.example.app")
        #expect(file.category == .cache)
        #expect(file.isDir)
    }

    @Test func classifyCoversKnownLocations() {
        #expect(FileInspector.classify("/Applications/Example.app") == .bundle)
        #expect(FileInspector.classify("/Users/x/Library/HTTPStorages/com.example") == .cache)
        #expect(FileInspector.classify("/Users/x/Library/Preferences/com.example.plist") == .preferences)
        #expect(FileInspector.classify("/Users/x/Library/Logs/Example") == .logs)
        #expect(FileInspector.classify("/Users/x/Library/Containers/com.example") == .containers)
        #expect(FileInspector.classify("/Users/x/Library/Application Support/Example") == .support)
        #expect(FileInspector.classify("/Library/LaunchDaemons/com.example.plist") == .launchAgent)
        #expect(FileInspector.classify("/private/tmp/com.example") == .other)
    }
}
