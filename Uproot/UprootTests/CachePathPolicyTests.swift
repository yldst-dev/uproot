import Foundation
import Testing
@testable import Uproot

@Suite struct CachePathPolicyTests {
    @Test func isCacheProtected() throws {
        let temp = try TempHome()
        let policy = temp.policy
        let blocked = [
            temp.home + "/Library/Caches/CloudKit",
            temp.home + "/Library/Caches/CloudKit/nested",
            temp.home + "/Library/Caches/com.apple.LaunchServices",
            temp.home + "/Library/Caches/com.apple.LaunchServices-231.csstore",
            temp.home + "/Library/Caches/com.apple.iconservices.store",
            temp.home + "/Library/Caches/com.apple.nsurlsessiond",
            "/System/Library/Caches/anything",
            "/Library/Caches/com.apple.kext.caches",
            "/Library/Caches/com.apple.kext.caches/Startup",
        ]
        for path in blocked {
            #expect(policy.isCacheProtected(path), "IsCacheProtected(\(path)) should be true")
        }

        let allowed = [
            temp.home + "/Library/Caches/com.apple.dt.Xcode",
            temp.home + "/Library/Caches/Homebrew",
            "/Library/Caches/com.apple.InferenceProviderService",
        ]
        for path in allowed {
            #expect(!policy.isCacheProtected(path), "IsCacheProtected(\(path)) should be false")
        }
    }

    @Test func validateRefusesProtectedCaches() throws {
        let temp = try TempHome()
        for path in [
            temp.home + "/Library/Caches/CloudKit",
            "/Library/Caches/com.apple.kext.caches",
        ] {
            #expect(throws: (any Error).self, "Validate(\(path)) should fail") {
                try temp.policy.validate(path)
            }
        }
    }

    @Test func validateAllowsCacheRoots() throws {
        let temp = try TempHome()
        for path in [
            temp.home + "/.npm/_cacache",
            temp.home + "/.cargo/registry/cache",
            temp.home + "/.gradle/caches",
            temp.home + "/.m2/repository",
            temp.home + "/.pub-cache",
            "/private/var/log/system.log.0.gz",
            "/private/var/tmp/leftover",
            "/.Spotlight-V100",
        ] {
            #expect(throws: Never.self, "Validate(\(path)) should pass") {
                try temp.policy.validate(path)
            }
        }
    }

    @Test func validateStillRefusesUnrelatedHomePaths() throws {
        let temp = try TempHome()
        for path in [
            temp.home + "/Documents",
            temp.home + "/.ssh/id_rsa",
            temp.home + "/.zshrc",
            "/private/var/db/lockdown",
        ] {
            #expect(throws: (any Error).self, "Validate(\(path)) should fail") {
                try temp.policy.validate(path)
            }
        }
    }
}

@Suite struct SystemPolicyTests {
    private struct FixedProbe: SystemProtectionProbe {
        let restricted: Bool

        func isRestricted(_ path: String) -> Bool {
            restricted
        }
    }

    @Test func systemVolumePathsAreUndeletable() {
        for path in [
            "/System/Applications/Chess.app",
            "/System/Applications/Safari.app",
            "/System/Applications/Utilities/Terminal.app",
            "/System/Library/CoreServices/Finder.app",
            "/System/Applications",
            "/System/Library",
            "/System/Applications/",
        ] {
            #expect(SystemPolicy.isUndeletableApp(appPath: path, protection: FixedProbe(restricted: false)), "\(path)")
        }
    }

    @Test func appleDistributedAppsOutsideSystemAreDeletable() {
        for path in [
            "/Applications/Xcode.app",
            "/Applications/GarageBand.app",
            "/Applications/iMovie.app",
            "/Applications/Final Cut Pro.app",
            "/Applications/Example.app",
            "/Users/demo/Applications/Example.app",
            "/Applications/SystemToolkit.app",
        ] {
            #expect(!SystemPolicy.isUndeletableApp(appPath: path, protection: FixedProbe(restricted: false)), "\(path)")
        }
    }

    @Test func restrictedAppsAreUndeletable() {
        #expect(SystemPolicy.isUndeletableApp(appPath: "/Applications/Safari.app", protection: FixedProbe(restricted: true)))
    }

    @Test func probeFailureCountsAsProtected() throws {
        let temp = try TempHome()
        let missing = temp.home + "/Missing.app"
        #expect(FileSystemProtectionProbe().isRestricted(missing))
        #expect(SystemPolicy.isUndeletableApp(appPath: missing, protection: FileSystemProtectionProbe()))
    }

    @Test func unrestrictedFileOnDiskIsNotProtected() throws {
        let temp = try TempHome()
        let path = temp.home + "/Plain.app"
        try mkdir(path)
        #expect(!FileSystemProtectionProbe().isRestricted(path))
    }

    @Test func safariOnRealDiskIsRestricted() {
        let path = "/Applications/Safari.app"
        guard FileManager.default.fileExists(atPath: path) else { return }
        #expect(FileSystemProtectionProbe().isRestricted(path))
        #expect(SystemPolicy.isUndeletableApp(appPath: path, protection: FileSystemProtectionProbe()))
    }
}
