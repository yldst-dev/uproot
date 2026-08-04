import Foundation

struct InstalledApp: Sendable, Equatable, Identifiable {
    var name: String
    var bundleID: String
    var path: String
    var size: Int64
    var iconFile: String
    var installedAt: Date?

    var id: String { path }
}

enum ResidualCategory: String, Sendable, CaseIterable, Comparable {
    case bundle
    case cache
    case preferences
    case logs
    case containers
    case support
    case launchAgent = "launchagent"
    case other

    static func < (lhs: ResidualCategory, rhs: ResidualCategory) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct ResidualFile: Sendable, Equatable, Identifiable {
    var path: String
    var category: ResidualCategory
    var size: Int64
    var isDir: Bool
    var needsRoot: Bool
    var protected: Bool

    init(path: String, category: ResidualCategory, size: Int64 = 0, isDir: Bool = false, needsRoot: Bool = false, protected: Bool = false) {
        self.path = path
        self.category = category
        self.size = size
        self.isDir = isDir
        self.needsRoot = needsRoot
        self.protected = protected
    }

    var id: String { path }
}

struct ScanResult: Sendable, Equatable {
    var appName: String
    var bundleID: String
    var residuals: [ResidualFile]
}

struct DeletionOutcome: Sendable, Equatable {
    var path: String
    var error: String = ""
    var trashedTo: String?
    var trashUnavailable: Bool = false

    var succeeded: Bool { error.isEmpty }
}

enum DeletionPhase: String, Sendable {
    case prepare
    case delete
}

enum ProgressEvent: Sendable, Equatable {
    case phase(DeletionPhase, count: Int)
    case item(DeletionOutcome)
}

typealias ProgressHandler = @Sendable (ProgressEvent) -> Void

struct DeletionReport: Sendable, Equatable {
    var outcomes: [DeletionOutcome] = []
    var freedBytes: Int64 = 0
    var logFile: String = ""
    var deletedCount: Int = 0
    var failedCount: Int = 0
}
