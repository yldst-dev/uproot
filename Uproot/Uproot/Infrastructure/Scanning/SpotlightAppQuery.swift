import Foundation

enum SpotlightAppQuery {
    @MainActor
    static func bundlePaths(inRoots roots: [String], timeout: Duration = .seconds(6)) async -> [String] {
        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "kMDItemContentTypeTree == %@", "com.apple.application-bundle")
        query.searchScopes = roots.map { URL(fileURLWithPath: $0) }

        guard query.start() else { return [] }
        defer { query.stop() }

        let deadline = ContinuousClock.now.advanced(by: timeout)
        while query.isGathering, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return [] }
        }
        guard !query.isGathering else { return [] }

        query.disableUpdates()
        var paths: [String] = []
        for index in 0..<query.resultCount {
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  path.hasSuffix(".app")
            else { continue }
            paths.append(path)
        }
        return paths
    }
}
