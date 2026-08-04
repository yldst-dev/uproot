import Foundation

struct FileInspector: PathInspecting {
    let policy: PathPolicy

    func inspect(_ path: String) throws -> ResidualFile {
        let target = policy.normalize(path)
        try policy.validate(target)
        let (size, isDir, exists) = DiskMetrics.size(target)
        if !exists && size == 0 {
            throw CleanerError.appNotFound(path)
        }
        return ResidualFile(
            path: target,
            category: Self.classify(target),
            size: size,
            isDir: isDir,
            needsRoot: policy.needsRoot(target)
        )
    }

    static func classify(_ path: String) -> ResidualCategory {
        let lower = path.lowercased()
        let base = (path as NSString).lastPathComponent.lowercased()
        if base.hasSuffix(".app"), lower.contains("/applications/") {
            return .bundle
        }
        if lower.contains("/caches/") || lower.contains("/httpstorages/") || lower.contains("/webkit/") {
            return .cache
        }
        if lower.contains("/preferences/") {
            return .preferences
        }
        if lower.contains("/logs/") {
            return .logs
        }
        if lower.contains("/containers/") || lower.contains("/application scripts/") {
            return .containers
        }
        if lower.contains("/application support/") {
            return .support
        }
        if lower.contains("/launchagents/") || lower.contains("/launchdaemons/")
            || lower.contains("/privilegedhelpertools/") || lower.contains("/startupitems/") {
            return .launchAgent
        }
        return .other
    }
}
