import Foundation
import Testing
@testable import Uproot

@Suite struct DeletionJournalTests {
    @Test func recordWritesSchemaCompatibleJSON() throws {
        let temp = try TempHome()
        let fixed = Date(timeIntervalSince1970: 1_700_000_000)
        let journal = try DeletionJournal(policy: temp.policy, now: { fixed })

        let path = try journal.record([
            ResidualFile(path: "/Library/Caches/com.example.app", category: .cache, size: 120, isDir: true, needsRoot: false),
            ResidualFile(path: temp.home + "/Library/Preferences/com.example.app.plist", category: .preferences, size: 30, isDir: false, needsRoot: true),
        ])

        #expect(path.hasPrefix(temp.home + "/.app-cleaner/deletion-log-"))
        #expect(path.hasSuffix(".json"))

        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(object["count"] as? Int == 2)
        #expect(object["totalSize"] as? Int == 150)
        let timestamp = try #require(object["timestamp"] as? String)
        #expect(ISO8601DateFormatter().date(from: timestamp) != nil)

        let targets = try #require(object["targets"] as? [[String: Any]])
        #expect(targets.count == 2)
        let first = targets[0]
        #expect(first["path"] as? String == "/Library/Caches/com.example.app")
        #expect(first["category"] as? String == "cache")
        #expect(first["size"] as? Int == 120)
        #expect(first["isDir"] as? Bool == true)
        #expect(first["needsRoot"] as? Bool == false)
        #expect(targets[1]["needsRoot"] as? Bool == true)
    }

    @Test func recordAvoidsFilenameCollisions() throws {
        let temp = try TempHome()
        let fixed = Date(timeIntervalSince1970: 1_700_000_000)
        let journal = try DeletionJournal(policy: temp.policy, now: { fixed })

        let first = try journal.record([ResidualFile(path: "/Library/Caches/a", category: .cache, size: 1)])
        let second = try journal.record([ResidualFile(path: "/Library/Caches/b", category: .cache, size: 2)])
        #expect(first != second)
        #expect(FileManager.default.fileExists(atPath: first))
        #expect(FileManager.default.fileExists(atPath: second))
    }

    @Test func initFailsWithoutHome() {
        #expect(throws: (any Error).self) {
            _ = try DeletionJournal(policy: PathPolicy(home: nil))
        }
    }
}
