import Foundation
@testable import Uproot

final class TempHome: @unchecked Sendable {
    let policy: PathPolicy
    let home: String
    private let root: URL

    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("appcleaner-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        policy = PathPolicy(home: root.path)
        home = policy.home
    }

    deinit {
        try? FileManager.default.removeItem(atPath: home)
    }
}

struct StubProtectionProbe: SystemProtectionProbe {
    var restricted: Set<String> = []

    func isRestricted(_ path: String) -> Bool {
        restricted.contains(path)
    }
}

struct StubGroupProbe: AppGroupProbe {
    var groups: [String] = []

    func groups(ofBundle path: String) -> [String] {
        groups
    }
}

func touch(_ path: String, size: Int = 0) throws {
    try FileManager.default.createDirectory(
        atPath: (path as NSString).deletingLastPathComponent,
        withIntermediateDirectories: true
    )
    try Data(count: size).write(to: URL(fileURLWithPath: path))
}

func mkdir(_ path: String) throws {
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
}

func allocatedSize(_ path: String) -> Int64 {
    let url = URL(fileURLWithPath: path)
    guard let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]) else {
        return 0
    }
    return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
}

@discardableResult
func writePlistBundle(
    in dir: String,
    name: String,
    values: [String: Any],
    binary: Bool = false
) throws -> String {
    let appPath = dir + "/" + name
    let contents = appPath + "/Contents"
    try FileManager.default.createDirectory(atPath: contents, withIntermediateDirectories: true)
    let data = try PropertyListSerialization.data(
        fromPropertyList: values,
        format: binary ? .binary : .xml,
        options: 0
    )
    try data.write(to: URL(fileURLWithPath: contents + "/Info.plist"))
    return appPath
}

func setTimes(_ path: String, to date: Date) throws {
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
    var url = URL(fileURLWithPath: path)
    var values = URLResourceValues()
    values.contentAccessDate = date
    try url.setResourceValues(values)
}

func discardTrashed(_ outcomes: [DeletionOutcome]) {
    for outcome in outcomes {
        if let trashed = outcome.trashedTo {
            try? FileManager.default.removeItem(atPath: trashed)
        }
    }
}
