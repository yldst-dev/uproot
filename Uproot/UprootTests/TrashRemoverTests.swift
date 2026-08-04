import Foundation
import Synchronization
import Testing
@testable import Uproot

@Suite struct TrashRemoverTests {
    @Test func guardRejectsUnsafeTargets() async throws {
        let temp = try TempHome()
        let remover = TrashRemover(policy: temp.policy)
        for target in [
            "", "/", "   ", "relative/path",
            "/System/Applications/Mail.app",
            "/System/Library/Fonts",
            "/System/Applications/Utilities/Terminal.app",
            "/usr/bin/env",
            "/bin/sh",
            "/private/etc/passwd",
            "/private/var/db/lockdown",
            "/Library/Apple/System",
        ] {
            await #expect(throws: (any Error).self, "guard(\(target)) should fail") {
                try await remover.guardTarget(target)
            }
        }
    }

    @Test func guardAcceptsTheAllowedRoots() async throws {
        let temp = try TempHome()
        let remover = TrashRemover(policy: temp.policy)
        for target in [
            temp.home + "/Library/Caches/com.example.app",
            temp.home + "/Applications/Example.app",
            "/Applications/Example.app",
            "/Library/Caches/com.example.app",
            "/private/var/db/receipts/com.example.app.bom",
            "/private/var/db/BootCaches/com.example.app",
            "/tmp/com.example.app",
        ] {
            await #expect(throws: Never.self, "guard(\(target)) should pass") {
                try await remover.guardTarget(temp.policy.normalize(target))
            }
        }
    }

    @Test func guardRejectsHomeOutsideLibraryAndApplications() async throws {
        let temp = try TempHome()
        let remover = TrashRemover(policy: temp.policy)
        for target in [
            temp.home + "/Documents/notes.txt",
            temp.home + "/Desktop",
            temp.home + "/.ssh/id_rsa",
            temp.home,
        ] {
            await #expect(throws: (any Error).self, "guard(\(target)) should fail") {
                try await remover.guardTarget(target)
            }
        }
    }

    @Test func guardFollowsSymlinksBeforeAccepting() async throws {
        let temp = try TempHome()
        let remover = TrashRemover(policy: temp.policy)
        let caches = temp.home + "/Library/Caches"
        try mkdir(caches)

        let escape = caches + "/escape"
        try FileManager.default.createSymbolicLink(atPath: escape, withDestinationPath: "/System/Library/Fonts")
        await #expect(throws: (any Error).self, "a link that resolves into a denied root must be refused") {
            try await remover.guardTarget(escape)
        }

        let real = caches + "/com.example.app"
        try mkdir(real)
        let inside = caches + "/inside"
        try FileManager.default.createSymbolicLink(atPath: inside, withDestinationPath: real)
        await #expect(throws: Never.self, "a link that stays inside an allowed root was refused") {
            try await remover.guardTarget(inside)
        }
    }

    @Test func guardAllowsAppleDistributedAppsOutsideSystem() async throws {
        let temp = try TempHome()
        let remover = TrashRemover(policy: temp.policy)
        let apps = temp.home + "/Applications"
        try mkdir(apps)

        let apple = try writePlistBundle(in: apps, name: "FakeAppleTool.app", values: [
            "CFBundleIdentifier": "com.apple.test.fakeapp",
        ])
        await #expect(throws: Never.self, "an unrestricted Apple distributed app must pass the guard") {
            try await remover.guardTarget(apple)
        }

        let third = try writePlistBundle(in: apps, name: "Example.app", values: [
            "CFBundleIdentifier": "com.example.app",
        ])
        await #expect(throws: Never.self, "third party app refused") {
            try await remover.guardTarget(third)
        }
    }

    @Test func guardRejectsRestrictedApps() async throws {
        let temp = try TempHome()
        let apps = temp.home + "/Applications"
        try mkdir(apps)
        let restricted = try writePlistBundle(in: apps, name: "Safari.app", values: [
            "CFBundleIdentifier": "com.apple.Safari",
        ])

        let remover = TrashRemover(
            policy: temp.policy,
            protection: StubProtectionProbe(restricted: [restricted])
        )
        do {
            try await remover.guardTarget(restricted)
            Issue.record("a SIP protected app must be refused")
        } catch let error as CleanerError {
            #expect(error.isProtected)
        }
    }

    @Test func removeAllDeletesAndRefuses() async throws {
        let temp = try TempHome()
        let target = temp.home + "/Library/Caches/com.example.app"
        try mkdir(target)

        let outcomes = await TrashRemover(policy: temp.policy).removeAll([
            target,
            "/System/Applications/Mail.app",
            temp.home + "/Library/Caches/com.example.missing",
        ], allowPermanent: false, notify: nil)
        defer { discardTrashed(outcomes) }

        #expect(outcomes.count == 3)
        #expect(outcomes[0].error.isEmpty, "error = \(outcomes[0].error)")
        #expect(!FileManager.default.fileExists(atPath: target), "target still present")
        #expect(outcomes[0].trashedTo != nil, "target must be moved to the Trash")
        #expect(!outcomes[1].error.isEmpty, "system app must be refused")
        #expect(outcomes[2].error.isEmpty, "a missing path should be a no-op")
    }

    @Test func removeAllDeletesAppleDistributedApp() async throws {
        let temp = try TempHome()
        let apps = temp.home + "/Applications"
        try mkdir(apps)
        let apple = try writePlistBundle(in: apps, name: "FakeBand.app", values: [
            "CFBundleIdentifier": "com.apple.test.fakeband",
        ])

        let outcomes = await TrashRemover(policy: temp.policy).removeAll([apple], allowPermanent: false, notify: nil)
        defer { discardTrashed(outcomes) }
        #expect(outcomes[0].error.isEmpty, "an unrestricted Apple distributed app must be deletable")
        #expect(!FileManager.default.fileExists(atPath: apple))
    }

    @Test func removeAllRefusesRestrictedApp() async throws {
        let temp = try TempHome()
        let apps = temp.home + "/Applications"
        try mkdir(apps)
        let restricted = try writePlistBundle(in: apps, name: "Safari.app", values: [
            "CFBundleIdentifier": "com.apple.Safari",
        ])

        let remover = TrashRemover(
            policy: temp.policy,
            protection: StubProtectionProbe(restricted: [restricted])
        )
        let outcomes = await remover.removeAll([restricted], allowPermanent: false, notify: nil)
        #expect(!outcomes[0].error.isEmpty, "a SIP protected app must be refused")
        #expect(FileManager.default.fileExists(atPath: restricted), "a SIP protected app must survive the delete request")
    }

    @Test func removeAllRefusesPathsOutsideAllowedRoots() async throws {
        let temp = try TempHome()
        let outcomes = await TrashRemover(policy: temp.policy).removeAll([
            "/etc/passwd",
            "/Users/other/Library/Caches/x",
        ], allowPermanent: false, notify: nil)

        for outcome in outcomes {
            #expect(!outcome.error.isEmpty, "\(outcome.path) was not refused")
        }
        #expect(FileManager.default.fileExists(atPath: "/etc/passwd"), "/etc/passwd must be untouched")
    }

    @Test func removeAllStopsOnCancelledContext() async throws {
        let temp = try TempHome()
        let target = temp.home + "/Library/Caches/com.example.app"
        try mkdir(target)
        let policy = temp.policy

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await TrashRemover(policy: policy).removeAll([target], allowPermanent: false, notify: nil)
        }
        let outcomes = await task.value

        #expect(!outcomes[0].error.isEmpty, "a cancelled item must report why it was skipped")
        #expect(FileManager.default.fileExists(atPath: target), "a cancelled run must not delete anything")
    }

    @Test func removeAllStreamsProgressPerItem() async throws {
        let temp = try TempHome()
        let caches = temp.home + "/Library/Caches"
        let targets = [
            caches + "/com.example.one",
            caches + "/com.example.two",
            caches + "/com.example.three",
        ]
        for target in targets {
            try mkdir(target)
        }

        let phases = Mutex<[DeletionPhase]>([])
        let items = Mutex<[DeletionOutcome]>([])
        let outcomes = await TrashRemover(policy: temp.policy).removeAll(targets, allowPermanent: false) { event in
            switch event {
            case .phase(let phase, _):
                phases.withLock { $0.append(phase) }
            case .item(let outcome):
                items.withLock { $0.append(outcome) }
            }
        }
        defer { discardTrashed(outcomes) }

        let seenItems = items.withLock { $0 }
        #expect(seenItems.count == targets.count, "expected one event per item")
        for (index, item) in seenItems.enumerated() {
            #expect(item.error.isEmpty, "item \(index) error = \(item.error)")
        }
        #expect(phases.withLock { $0 } == [.prepare, .delete])
    }

    @Test func needsFullDiskAccess() throws {
        let temp = try TempHome()
        for path in [
            temp.home + "/Library/Containers/com.example.app",
            temp.home + "/Library/Group Containers/TEAM.com.example",
            temp.home + "/Library/Application Scripts/com.example.app",
        ] {
            #expect(temp.policy.needsFullDiskAccess(path), "NeedsFullDiskAccess(\(path)) = false")
        }
        for path in [
            temp.home + "/Library/Caches/com.example.app",
            "/Library/LaunchDaemons/com.example.plist",
            temp.home + "/Library/ContainersOther",
        ] {
            #expect(!temp.policy.needsFullDiskAccess(path), "NeedsFullDiskAccess(\(path)) = true")
        }
    }

    @Test func removeAllExplainsMissingFullDiskAccess() async throws {
        let temp = try TempHome()
        try #require(!temp.policy.hasFullDiskAccess())
        let containers = temp.home + "/Library/Containers"
        let target = containers + "/com.example.app"
        try mkdir(target)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: containers)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: containers)
        }

        let outcomes = await TrashRemover(policy: temp.policy).removeAll([target], allowPermanent: false, notify: nil)
        #expect(outcomes[0].error == TrashRemover.fullDiskAccessHint, "error = \(outcomes[0].error)")
    }

    @Test func permanentFallbackNeedsConsent() async throws {
        let temp = try TempHome()
        let containers = temp.home + "/Library/Containers"
        let target = containers + "/com.example.app"
        try mkdir(target)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: containers)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: containers)
        }

        let refused = await TrashRemover(policy: temp.policy).removeAll([target], allowPermanent: false, notify: nil)
        #expect(!refused[0].succeeded)
        #expect(refused[0].trashUnavailable)
        #expect(FileManager.default.fileExists(atPath: target), "no permanent deletion without consent")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: containers)
        let outcomes = await TrashRemover(policy: temp.policy).removeAll([target], allowPermanent: true, notify: nil)
        defer { discardTrashed(outcomes) }
        #expect(outcomes[0].succeeded)
        #expect(!FileManager.default.fileExists(atPath: target))
    }
}
