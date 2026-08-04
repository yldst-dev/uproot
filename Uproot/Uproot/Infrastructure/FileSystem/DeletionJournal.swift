import Foundation

struct DeletionJournal: DeletionRecording {
    let directory: String
    let now: @Sendable () -> Date

    init(policy: PathPolicy, now: @escaping @Sendable () -> Date = { Date() }) throws {
        guard !policy.home.isEmpty else {
            throw CleanerError.homeUnavailable
        }
        self.directory = policy.join(".app-cleaner")
        self.now = now
        try FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private struct Entry: Encodable {
        let path: String
        let category: String
        let size: Int64
        let isDir: Bool
        let needsRoot: Bool
    }

    private struct Payload: Encodable {
        let timestamp: String
        let count: Int
        let totalSize: Int64
        let targets: [Entry]
    }

    func record(_ entries: [ResidualFile]) throws -> String {
        let stampFormatter = DateFormatter()
        stampFormatter.dateFormat = "yyyyMMdd-HHmmss"
        stampFormatter.locale = Locale(identifier: "en_US_POSIX")
        let stamp = stampFormatter.string(from: now())

        var path = directory + "/deletion-log-\(stamp).json"
        var attempt = 1
        while attempt < 100, FileManager.default.fileExists(atPath: path) {
            path = directory + "/deletion-log-\(stamp)-\(attempt).json"
            attempt += 1
        }

        var totalSize: Int64 = 0
        var targets: [Entry] = []
        targets.reserveCapacity(entries.count)
        for entry in entries {
            totalSize += entry.size
            targets.append(Entry(
                path: entry.path,
                category: entry.category.rawValue,
                size: entry.size,
                isDir: entry.isDir,
                needsRoot: entry.needsRoot
            ))
        }

        let timestampFormatter = ISO8601DateFormatter()
        timestampFormatter.formatOptions = [.withInternetDateTime]
        let payload = Payload(
            timestamp: timestampFormatter.string(from: now()),
            count: entries.count,
            totalSize: totalSize,
            targets: targets
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data: Data
        do {
            data = try encoder.encode(payload)
        } catch {
            throw CleanerError.journalFailed(String(localized: "encode deletion log: \(error.localizedDescription)"))
        }

        guard FileManager.default.createFile(
            atPath: path,
            contents: data,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw CleanerError.journalFailed(String(localized: "write deletion log: \(path)"))
        }
        return path
    }
}
