import Foundation

struct DeleteFilesUseCase: Sendable {
    let inspector: any PathInspecting
    let remover: any FileRemover
    let recorder: any DeletionRecording

    func execute(paths: [String], allowPermanent: Bool = false, notify: ProgressHandler? = nil) async throws -> DeletionReport {
        let requested = Self.dedupe(paths)
        guard !requested.isEmpty else {
            throw CleanerError.emptySelection
        }

        var targets: [ResidualFile] = []
        var accepted: [String] = []
        var sizes: [String: Int64] = [:]
        var rejected: [(path: String, reason: String)] = []

        for path in requested {
            do {
                let file = try inspector.inspect(path)
                targets.append(file)
                accepted.append(file.path)
                sizes[file.path] = file.size
            } catch {
                rejected.append((path, Self.reason(error)))
            }
        }

        var report = DeletionReport()
        if !targets.isEmpty {
            report.logFile = try recorder.record(targets)
        }

        for (path, why) in rejected {
            let outcome = DeletionOutcome(path: path, error: why)
            report.outcomes.append(outcome)
            report.failedCount += 1
            notify?(.item(outcome))
        }

        guard !accepted.isEmpty else { return report }

        for outcome in await remover.removeAll(accepted, allowPermanent: allowPermanent, notify: notify) {
            report.outcomes.append(outcome)
            if outcome.succeeded {
                report.deletedCount += 1
                report.freedBytes += sizes[outcome.path] ?? 0
            } else {
                report.failedCount += 1
            }
        }
        return report
    }

    static func dedupe(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for path in paths where !path.isEmpty && seen.insert(path).inserted {
            out.append(path)
        }
        return out
    }

    static func reason(_ error: Error) -> String {
        guard let cleaner = error as? CleanerError else {
            return error.localizedDescription
        }
        if cleaner.isProtected {
            return String(localized: "system integrity protection")
        }
        if cleaner.isPathNotAllowed {
            return String(localized: "path outside allowed roots")
        }
        return cleaner.errorDescription ?? String(describing: cleaner)
    }
}
