import Foundation

struct ScanAppsUseCase: Sendable {
    let apps: any AppRepository

    func execute() async throws -> [InstalledApp] {
        try await apps.list()
    }
}

struct ScanResidualsUseCase: Sendable {
    let apps: any AppRepository
    let residuals: any ResidualRepository

    func execute(appPaths: [String]) async throws -> [ScanResult] {
        guard !appPaths.isEmpty else {
            throw CleanerError.emptySelection
        }
        let apps = self.apps
        let residuals = self.residuals
        let ownership = await apps.ownership()

        var results = [ScanResult?](repeating: nil, count: appPaths.count)
        try await withThrowingTaskGroup(of: (Int, ScanResult).self) { group in
            for (index, path) in appPaths.enumerated() {
                group.addTask {
                    let app = try await apps.findByPath(path)
                    let files = try await residuals.scan(app: app, ownership: ownership)
                    return (index, ScanResult(appName: app.name, bundleID: app.bundleID, residuals: files))
                }
            }
            for try await (index, result) in group {
                results[index] = result
            }
        }
        return results.compactMap { $0 }
    }
}

struct ScanCachesUseCase: Sendable {
    let apps: any AppRepository
    let caches: any CacheRepository

    func execute(emit: (@Sendable (CacheGroup) -> Void)?) async throws -> CacheReport {
        let installed = Set(try await apps.list().map(\.bundleID))
        return try await caches.scan(installed: installed, emit: emit)
    }
}
