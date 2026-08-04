import Foundation
import Testing
@testable import Uproot

@Suite struct AppCatalogTests {
    @discardableResult
    private func writeApp(in dir: String, name: String, bundleID: String) throws -> String {
        try writePlistBundle(in: dir, name: name, values: [
            "CFBundleIdentifier": bundleID,
            "CFBundleName": String(name.dropLast(4)),
        ])
    }

    @Test func listKeepsAppleDistributedApps() async throws {
        let temp = try TempHome()
        let userApps = temp.home + "/Applications"
        try mkdir(userApps)
        try writeApp(in: userApps, name: "Xcode.app", bundleID: "com.apple.dt.Xcode")
        try writeApp(in: userApps, name: "Example.app", bundleID: "com.example.app")
        try writeApp(in: userApps, name: "Appleseed.app", bundleID: "com.appleseed.tool")

        let catalog = AppCatalog(policy: temp.policy, roots: [userApps], useSpotlight: false)
        let apps = try await catalog.list()
        let found = Set(apps.map(\.bundleID))

        #expect(found.contains("com.apple.dt.Xcode"), "Apple distributed app outside /System must be listed")
        #expect(found.contains("com.example.app"))
        #expect(found.contains("com.appleseed.tool"))
    }

    @Test func listExcludesRestrictedApps() async throws {
        let temp = try TempHome()
        let userApps = temp.home + "/Applications"
        try mkdir(userApps)
        let restricted = try writeApp(in: userApps, name: "Safari.app", bundleID: "com.apple.Safari")
        try writeApp(in: userApps, name: "Example.app", bundleID: "com.example.app")

        let catalog = AppCatalog(
            policy: temp.policy,
            roots: [userApps],
            useSpotlight: false,
            protection: StubProtectionProbe(restricted: [restricted])
        )
        let apps = try await catalog.list()
        let found = Set(apps.map(\.bundleID))

        #expect(!found.contains("com.apple.Safari"), "SIP protected app must be excluded")
        #expect(found.contains("com.example.app"))
    }

    @Test func listSortsByName() async throws {
        let temp = try TempHome()
        let userApps = temp.home + "/Applications"
        try mkdir(userApps)
        try writeApp(in: userApps, name: "beta.app", bundleID: "com.example.beta")
        try writeApp(in: userApps, name: "Alpha.app", bundleID: "com.example.alpha")

        let catalog = AppCatalog(policy: temp.policy, roots: [userApps], useSpotlight: false)
        let apps = try await catalog.list()
        #expect(apps.map(\.name) == ["Alpha", "beta"])
    }

    @Test func findByPathAllowsAppleDistributedApps() async throws {
        let temp = try TempHome()
        let userApps = temp.home + "/Applications"
        try mkdir(userApps)
        let path = try writeApp(in: userApps, name: "GarageBand.app", bundleID: "com.apple.garageband10")

        let catalog = AppCatalog(policy: temp.policy, roots: [userApps], useSpotlight: false)
        let app = try await catalog.findByPath(path)
        #expect(app.bundleID == "com.apple.garageband10")
    }

    @Test func findByPathRefusesRestrictedApps() async throws {
        let temp = try TempHome()
        let userApps = temp.home + "/Applications"
        try mkdir(userApps)
        let path = try writeApp(in: userApps, name: "Safari.app", bundleID: "com.apple.Safari")

        let catalog = AppCatalog(
            policy: temp.policy,
            roots: [userApps],
            useSpotlight: false,
            protection: StubProtectionProbe(restricted: [path])
        )
        await #expect(throws: (any Error).self, "expected refusal for a SIP protected app") {
            _ = try await catalog.findByPath(path)
        }
    }

    @Test func findByPathRefusesOutsideRoots() async throws {
        let temp = try TempHome()
        let userApps = temp.home + "/Applications"
        try mkdir(userApps)

        let catalog = AppCatalog(policy: temp.policy, roots: [userApps], useSpotlight: false)
        await #expect(throws: (any Error).self) {
            _ = try await catalog.findByPath(temp.home + "/Elsewhere/Example.app")
        }
    }
}
