import Foundation

protocol AppRepository: Sendable {
    func list() async throws -> [InstalledApp]
    func findByPath(_ path: String) async throws -> InstalledApp
    func findByBundleID(_ bundleID: String) async throws -> InstalledApp
    func ownership() async -> AppOwnership
}

struct AppOwnership: Sendable, Equatable {
    var installedIDs: Set<String> = []
    var sharedIDs: Set<String> = []
}

protocol AppGroupProbe: Sendable {
    func groups(ofBundle path: String) -> [String]
}

protocol ResidualRepository: Sendable {
    func scan(app: InstalledApp, ownership: AppOwnership) async throws -> [ResidualFile]
}

protocol CacheRepository: Sendable {
    func scan(installed: Set<String>, emit: (@Sendable (CacheGroup) -> Void)?) async throws -> CacheReport
}

struct AccessStatus: Sendable, Equatable {
    var granted: Bool
    var opened: Bool = false
    var executable: String = ""
}

protocol SettingsOpener: Sendable {
    func openFullDiskAccess() async throws
    func executable() -> String
}

protocol AccessProbe: Sendable {
    func hasFullDiskAccess() -> Bool
}

protocol PathInspecting: Sendable {
    func inspect(_ path: String) throws -> ResidualFile
}

protocol FileRemover: Sendable {
    func removeAll(_ paths: [String], allowPermanent: Bool, notify: ProgressHandler?) async -> [DeletionOutcome]
}

protocol DeletionRecording: Sendable {
    func record(_ entries: [ResidualFile]) throws -> String
}
