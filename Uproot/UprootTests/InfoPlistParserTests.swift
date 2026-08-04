import Foundation
import Testing
@testable import Uproot

@Suite struct InfoPlistParserTests {
    @Test func parseBundleXML() throws {
        let temp = try TempHome()
        let path = try writePlistBundle(in: temp.home, name: "Example.app", values: [
            "CFBundleIdentifier": "com.example.app",
            "CFBundleName": "Example",
            "CFBundleIconFile": "AppIcon",
        ])

        let info = try InfoPlistParser.parseBundle(appPath: path)
        #expect(info.identifier == "com.example.app")
        #expect(info.name == "Example")
        #expect(info.iconFile == "AppIcon")
    }

    @Test func parseBundleBinary() throws {
        let temp = try TempHome()
        let path = try writePlistBundle(in: temp.home, name: "Binary.app", values: [
            "CFBundleIdentifier": "com.example.binary",
            "CFBundleDisplayName": "Binary Display",
        ], binary: true)

        let info = try InfoPlistParser.parseBundle(appPath: path)
        #expect(info.identifier == "com.example.binary")
        #expect(info.name == "Binary Display")
    }

    @Test func parseBundleFallsBackToFileName() throws {
        let temp = try TempHome()
        let path = try writePlistBundle(in: temp.home, name: "No Name.app", values: [
            "CFBundleIdentifier": "com.example.noname",
        ])

        let info = try InfoPlistParser.parseBundle(appPath: path)
        #expect(info.name == "No Name")
    }

    @Test func parseBundleRequiresIdentifier() throws {
        let temp = try TempHome()
        let path = try writePlistBundle(in: temp.home, name: "Anon.app", values: [
            "CFBundleName": "Anon",
        ])

        do {
            _ = try InfoPlistParser.parseBundle(appPath: path)
            Issue.record("expected noBundleID error")
        } catch let error as CleanerError {
            guard case .noBundleID = error else {
                Issue.record("unexpected error: \(error)")
                return
            }
        }
    }

    @Test func parseBundleMissingFile() throws {
        let temp = try TempHome()
        #expect(throws: (any Error).self) {
            _ = try InfoPlistParser.parseBundle(appPath: temp.home + "/Missing.app")
        }
    }
}
