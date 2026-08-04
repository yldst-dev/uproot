import Foundation

enum CacheCategory: String, Sendable, CaseIterable {
    case userCache = "user_cache"
    case systemCache = "system_cache"
    case browser
    case developer
    case logs
    case crashReports = "crash_reports"
    case mailAttachments = "mail_attachments"
    case tempFiles = "temp_files"
    case misc

    var label: String {
        switch self {
        case .userCache: String(localized: "App Caches")
        case .systemCache: String(localized: "System Caches")
        case .browser: String(localized: "Browser Caches")
        case .developer: String(localized: "Developer Caches")
        case .logs: String(localized: "Logs")
        case .crashReports: String(localized: "Crash Reports")
        case .mailAttachments: String(localized: "Mail Attachments")
        case .tempFiles: String(localized: "Temporary Files")
        case .misc: String(localized: "Other Large Caches")
        }
    }

    static let scanOrder: [CacheCategory] = [
        .developer, .browser, .userCache, .misc, .mailAttachments,
        .crashReports, .logs, .tempFiles, .systemCache,
    ]
}

enum SafetyLevel: String, Sendable, CaseIterable, Comparable {
    case safe
    case caution
    case risky

    private var rank: Int {
        switch self {
        case .safe: 0
        case .caution: 1
        case .risky: 2
        }
    }

    static func < (lhs: SafetyLevel, rhs: SafetyLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

struct CacheEntry: Sendable, Equatable, Identifiable {
    var path: String
    var category: CacheCategory
    var safety: SafetyLevel
    var size: Int64
    var isDir: Bool
    var description: String
    var lastAccess: Date?
    var orphan: Bool = false
    var stale: Bool = false

    var id: String { path }
}

struct CacheGroup: Sendable, Equatable, Identifiable {
    var category: CacheCategory
    var label: String
    var totalSize: Int64
    var entries: [CacheEntry]

    var id: CacheCategory { category }
}

struct CacheReport: Sendable, Equatable {
    var groups: [CacheGroup] = []
    var totalSize: Int64 = 0
    var safeSize: Int64 = 0
    var cautionSize: Int64 = 0
    var riskySize: Int64 = 0
}
