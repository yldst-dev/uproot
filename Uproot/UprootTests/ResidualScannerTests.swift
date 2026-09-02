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

        let files = try await ResidualScanner(policy: temp.policy).scan(app: app, ownership: AppOwnership(installedIDs: [app.bundleID]))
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

        let files = try await ResidualScanner(policy: temp.policy).scan(app: app, ownership: AppOwnership(installedIDs: [app.bundleID]))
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

        let files = try await ResidualScanner(policy: temp.policy).scan(app: app, ownership: AppOwnership(installedIDs: [app.bundleID]))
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

    @Test func scanFindsExtensionResidualsFromEmbeddedBundles() async throws {
        let temp = try TempHome()
        let home = temp.home
        let mainID = "com.userscripts.macos"
        let extensionID = "com.userscripts.macos.Userscripts-Mac-Safari-Extension"

        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Userscripts.app",
            values: ["CFBundleIdentifier": mainID, "CFBundleName": "Userscripts"]
        )
        try writePlistBundle(
            in: appPath + "/Contents/PlugIns",
            name: "Userscripts Safari Extension.appex",
            values: ["CFBundleIdentifier": extensionID]
        )

        try mkdir(home + "/Library/Containers/" + mainID)
        try touch(home + "/Library/Containers/" + extensionID + "/Data/blob", size: 300)
        try mkdir(home + "/Library/Application Scripts/" + extensionID)

        let app = InstalledApp(
            name: "Userscripts",
            bundleID: mainID,
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let files = try await ResidualScanner(policy: temp.policy).scan(app: app, ownership: AppOwnership(installedIDs: [mainID]))
        let found = index(files)

        for path in [
            home + "/Library/Containers/" + mainID,
            home + "/Library/Containers/" + extensionID,
            home + "/Library/Application Scripts/" + extensionID,
        ] {
            let file = try #require(found[path], "missing \(path)")
            #expect(file.category == .containers, "\(path) category")
        }
    }

    @Test func embeddedIdentifiersCoverPluginsHelpersAndNestedBundles() throws {
        let temp = try TempHome()
        let appPath = try writePlistBundle(
            in: temp.home + "/Applications",
            name: "Host.app",
            values: ["CFBundleIdentifier": "com.example.host"]
        )
        try writePlistBundle(in: appPath + "/Contents/PlugIns", name: "Share.appex",
                             values: ["CFBundleIdentifier": "com.example.host.share"])
        try writePlistBundle(in: appPath + "/Contents/XPCServices", name: "Worker.xpc",
                             values: ["CFBundleIdentifier": "com.example.host.worker"])
        try writePlistBundle(in: appPath + "/Contents/Library/LoginItems", name: "Launcher.app",
                             values: ["CFBundleIdentifier": "com.example.host.launcher"])
        try writePlistBundle(in: appPath + "/Contents/Helpers", name: "Helper.app",
                             values: ["CFBundleIdentifier": "com.example.host.helper"])
        try writePlistBundle(in: appPath + "/Contents/MacOS", name: "Inner.app",
                             values: ["CFBundleIdentifier": "com.example.host.inner"])
        try writePlistBundle(in: appPath + "/Contents/Frameworks", name: "Embedded.app",
                             values: ["CFBundleIdentifier": "com.example.host.embedded"])
        try writePlistBundle(in: appPath + "/Contents/Helpers/Helper.app/Contents/XPCServices",
                             name: "Deep.xpc",
                             values: ["CFBundleIdentifier": "com.example.host.helper.deep"])

        let found = Set(EmbeddedBundles.identifiers(inBundle: appPath))
        #expect(found == [
            "com.example.host.share",
            "com.example.host.worker",
            "com.example.host.launcher",
            "com.example.host.helper",
            "com.example.host.inner",
            "com.example.host.embedded",
            "com.example.host.helper.deep",
        ])
    }

    @Test func prefixGlobSkipsContainersOwnedByOtherApps() async throws {
        let temp = try TempHome()
        let home = temp.home
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Chrome.app",
            values: ["CFBundleIdentifier": "com.google.Chrome"]
        )
        try mkdir(home + "/Library/Containers/com.google.Chrome.helper")
        try mkdir(home + "/Library/Containers/com.google.Chrome.canary")
        try mkdir(home + "/Library/Containers/com.google.Chrome.canary.helper")

        let app = InstalledApp(
            name: "Chrome",
            bundleID: "com.google.Chrome",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let files = try await ResidualScanner(policy: temp.policy).scan(
            app: app,
            ownership: AppOwnership(installedIDs: ["com.google.Chrome", "com.google.Chrome.canary"])
        )
        let found = index(files)

        #expect(found[home + "/Library/Containers/com.google.Chrome.helper"] != nil,
                "extension container of the scanned app should match")
        #expect(found[home + "/Library/Containers/com.google.Chrome.canary"] == nil,
                "another installed app must not be swept in")
        #expect(found[home + "/Library/Containers/com.google.Chrome.canary.helper"] == nil,
                "extension container of another installed app must not be swept in")
    }

    @Test func prefixGlobStaysOffWhenInstalledAppsAreUnknown() async throws {
        let temp = try TempHome()
        let home = temp.home
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Chrome.app",
            values: ["CFBundleIdentifier": "com.google.Chrome"]
        )
        try mkdir(home + "/Library/Containers/com.google.Chrome")
        try mkdir(home + "/Library/Containers/com.google.Chrome.helper")

        let app = InstalledApp(
            name: "Chrome",
            bundleID: "com.google.Chrome",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let files = try await ResidualScanner(policy: temp.policy).scan(app: app, ownership: AppOwnership())
        let found = index(files)

        #expect(found[home + "/Library/Containers/com.google.Chrome"] != nil,
                "exact container rule still applies")
        #expect(found[home + "/Library/Containers/com.google.Chrome.helper"] == nil,
                "guarded rules must stay off without a known app list")
    }

    @Test func embeddedIdentifierOfAnotherInstalledAppIsIgnored() async throws {
        let temp = try TempHome()
        let home = temp.home
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Launcher.app",
            values: ["CFBundleIdentifier": "com.example.launcher"]
        )
        try writePlistBundle(
            in: appPath + "/Contents/Helpers",
            name: "Other.app",
            values: ["CFBundleIdentifier": "com.other.app"]
        )
        try mkdir(home + "/Library/Containers/com.other.app")

        let app = InstalledApp(
            name: "Launcher",
            bundleID: "com.example.launcher",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let files = try await ResidualScanner(policy: temp.policy).scan(
            app: app,
            ownership: AppOwnership(installedIDs: ["com.example.launcher", "com.other.app"])
        )
        #expect(index(files)[home + "/Library/Containers/com.other.app"] == nil,
                "a separately installed app must not be pulled in through an embedded copy")
    }

    @Test func claimedByOtherAppMatchesExactAndNestedIdentifiers() {
        let installed: Set<String> = ["com.google.Chrome", "com.google.Chrome.canary"]
        #expect(ResidualScanner.claimedByOtherApp("com.google.Chrome.canary", ownID: "com.google.Chrome", installed: installed))
        #expect(ResidualScanner.claimedByOtherApp("com.google.Chrome.canary.helper", ownID: "com.google.Chrome", installed: installed))
        #expect(!ResidualScanner.claimedByOtherApp("com.google.Chrome.helper", ownID: "com.google.Chrome", installed: installed))
        #expect(!ResidualScanner.claimedByOtherApp("com.google.Chromecast", ownID: "com.google.Chrome", installed: installed))
    }

    @Test func embeddedIdentifierSharedBySeveralInstalledAppsIsIgnored() async throws {
        let temp = try TempHome()
        let home = temp.home
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Keynote.app",
            values: ["CFBundleIdentifier": "com.apple.iWork.Keynote"]
        )
        try writePlistBundle(
            in: appPath + "/Contents/PlugIns",
            name: "Accessor.appex",
            values: ["CFBundleIdentifier": "com.apple.iWork.ExternalResourceAccessor"]
        )
        try writePlistBundle(
            in: appPath + "/Contents/PlugIns",
            name: "Notify.appex",
            values: ["CFBundleIdentifier": "com.apple.iWork.Keynote.NotificationServiceExtension"]
        )
        try mkdir(home + "/Library/Containers/com.apple.iWork.ExternalResourceAccessor")
        try mkdir(home + "/Library/Containers/com.apple.iWork.Keynote.NotificationServiceExtension")

        let app = InstalledApp(
            name: "Keynote",
            bundleID: "com.apple.iWork.Keynote",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let ownership = AppOwnership(
            installedIDs: ["com.apple.iWork.Keynote", "com.apple.iWork.Pages"],
            sharedIDs: ["com.apple.iWork.ExternalResourceAccessor"]
        )
        let files = try await ResidualScanner(policy: temp.policy).scan(app: app, ownership: ownership)
        let found = index(files)

        #expect(found[home + "/Library/Containers/com.apple.iWork.Keynote.NotificationServiceExtension"] != nil,
                "an extension owned only by this app should match")
        #expect(found[home + "/Library/Containers/com.apple.iWork.ExternalResourceAccessor"] == nil,
                "an extension shared with other installed apps must be left alone")
    }

    @Test func scanFindsAppGroupContainersFromEntitlements() async throws {
        let temp = try TempHome()
        let home = temp.home
        let group = "2BUA8C4S2C.com.example"
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Example.app",
            values: ["CFBundleIdentifier": "com.example.app"]
        )
        try mkdir(home + "/Library/Group Containers/" + group)
        try mkdir(home + "/Library/Application Scripts/" + group)
        try touch(home + "/Library/Preferences/group.com.example.plist", size: 20)

        let app = InstalledApp(
            name: "Example",
            bundleID: "com.example.app",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let scanner = ResidualScanner(
            policy: temp.policy,
            appGroups: StubGroupProbe(groups: [group, "group.com.example"])
        )
        let found = index(try await scanner.scan(
            app: app,
            ownership: AppOwnership(installedIDs: ["com.example.app"])
        ))

        for path in [
            home + "/Library/Group Containers/" + group,
            home + "/Library/Application Scripts/" + group,
        ] {
            let file = try #require(found[path], "missing \(path)")
            #expect(file.category == .containers, "\(path) category")
        }
        let preference = try #require(found[home + "/Library/Preferences/group.com.example.plist"])
        #expect(preference.category == .preferences)
    }

    @Test func appGroupSharedWithAnotherInstalledAppIsIgnored() async throws {
        let temp = try TempHome()
        let home = temp.home
        let shared = "2DC432GLL2.com.example.shared"
        let own = "2DC432GLL2.com.example.own"
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Example.app",
            values: ["CFBundleIdentifier": "com.example.app"]
        )
        try mkdir(home + "/Library/Group Containers/" + shared)
        try mkdir(home + "/Library/Group Containers/" + own)

        let app = InstalledApp(
            name: "Example",
            bundleID: "com.example.app",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let scanner = ResidualScanner(
            policy: temp.policy,
            appGroups: StubGroupProbe(groups: [shared, own])
        )
        let found = index(try await scanner.scan(
            app: app,
            ownership: AppOwnership(installedIDs: ["com.example.app"], sharedIDs: [shared])
        ))

        #expect(found[home + "/Library/Group Containers/" + own] != nil,
                "a group only this app declares should match")
        #expect(found[home + "/Library/Group Containers/" + shared] == nil,
                "a group another installed app also declares must be left alone")
    }

    @Test func guardedPrefixRulesCoverPreferencesStorageAndReceipts() async throws {
        let temp = try TempHome()
        let home = temp.home
        let appPath = try writePlistBundle(
            in: home + "/Applications",
            name: "Chrome.app",
            values: ["CFBundleIdentifier": "com.google.Chrome"]
        )
        try touch(home + "/Library/Preferences/com.google.Chrome.app.abcdef.plist", size: 10)
        try touch(home + "/Library/Preferences/com.google.Chrome.canary.plist", size: 10)
        try mkdir(home + "/Library/HTTPStorages/com.google.Chrome.helper")
        try mkdir(home + "/Library/WebKit/com.google.Chrome.helper")
        try mkdir(home + "/Library/Logs/com.google.Chrome.helper")
        try touch(home + "/Library/Receipts/com.google.Chrome.bom", size: 10)

        let app = InstalledApp(
            name: "Chrome",
            bundleID: "com.google.Chrome",
            path: appPath,
            size: 0,
            iconFile: "",
            installedAt: nil
        )
        let found = index(try await ResidualScanner(policy: temp.policy).scan(
            app: app,
            ownership: AppOwnership(installedIDs: ["com.google.Chrome", "com.google.Chrome.canary"])
        ))

        for path in [
            home + "/Library/Preferences/com.google.Chrome.app.abcdef.plist",
            home + "/Library/HTTPStorages/com.google.Chrome.helper",
            home + "/Library/WebKit/com.google.Chrome.helper",
            home + "/Library/Logs/com.google.Chrome.helper",
            home + "/Library/Receipts/com.google.Chrome.bom",
        ] {
            #expect(found[path] != nil, "missing \(path)")
        }
        #expect(found[home + "/Library/Preferences/com.google.Chrome.canary.plist"] == nil,
                "preferences of another installed app must not be swept in")
    }
}
