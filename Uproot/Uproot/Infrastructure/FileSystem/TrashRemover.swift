import AppKit
import Foundation

struct TrashRemover: FileRemover {
    let policy: PathPolicy
    var protection: any SystemProtectionProbe = FileSystemProtectionProbe()

    static let fullDiskAccessHint = String(
        localized: "macOS blocks this path until Full Disk Access is granted; open System Settings, Privacy & Security, Full Disk Access, then enable Uproot"
    )

    func removeAll(_ paths: [String], allowPermanent: Bool, notify: ProgressHandler?) async -> [DeletionOutcome] {
        var outcomes: [DeletionOutcome] = []
        outcomes.reserveCapacity(paths.count)

        notify?(.phase(.prepare, count: paths.count))
        var accepted: [Int] = []
        for (index, raw) in paths.enumerated() {
            let target = policy.normalize(raw)
            outcomes.append(DeletionOutcome(path: target))
            do {
                try await guardTarget(target)
                accepted.append(index)
            } catch {
                outcomes[index].error = Self.describe(error)
                notify?(.item(outcomes[index]))
            }
        }

        notify?(.phase(.delete, count: accepted.count))
        for index in accepted {
            if Task.isCancelled {
                outcomes[index].error = String(localized: "stopped before this item was removed")
                notify?(.item(outcomes[index]))
                continue
            }
            remove(&outcomes[index], allowPermanent: allowPermanent)
            notify?(.item(outcomes[index]))
        }
        return outcomes
    }

    func guardTarget(_ target: String) async throws {
        let trimmed = target.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || target == "/" || !target.hasPrefix("/") {
            throw CleanerError.unsafeTarget(target)
        }
        try policy.validate(target)

        if SystemPolicy.isSystemPath(target) {
            throw CleanerError.protectedPath(target)
        }
        if DiskMetrics.exists(target), protection.isRestricted(target) {
            throw CleanerError.protectedPath(target)
        }
        let bundleID = Self.bundleID(of: target)
        if !bundleID.isEmpty {
            let running = await MainActor.run {
                !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
            }
            if running {
                throw CleanerError.appRunning((target as NSString).lastPathComponent)
            }
        }
    }

    static func bundleID(of target: String) -> String {
        guard target.lowercased().hasSuffix(".app") else { return "" }
        guard let info = try? InfoPlistParser.parseBundle(appPath: target) else { return "" }
        return info.identifier
    }

    private func remove(_ outcome: inout DeletionOutcome, allowPermanent: Bool) {
        guard DiskMetrics.exists(outcome.path) else { return }
        let url = URL(fileURLWithPath: outcome.path)
        var trashed: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
            outcome.trashedTo = trashed?.path
            return
        } catch {
            if allowPermanent {
                do {
                    try FileManager.default.removeItem(at: url)
                    return
                } catch {
                    outcome.error = explain(outcome.path, reason: error.localizedDescription)
                    return
                }
            }
            outcome.trashUnavailable = true
            outcome.error = explain(outcome.path, reason: String(localized: "could not move to Trash: \(error.localizedDescription)"))
        }
    }

    func explain(_ path: String, reason: String) -> String {
        if policy.needsFullDiskAccess(path) && !policy.hasFullDiskAccess() {
            return Self.fullDiskAccessHint
        }
        return reason
    }

    static func describe(_ error: Error) -> String {
        if let cleaner = error as? CleanerError {
            return cleaner.errorDescription ?? String(describing: cleaner)
        }
        return error.localizedDescription
    }
}
