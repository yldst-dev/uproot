import Foundation
import Observation

@MainActor
@Observable
final class CachesViewModel {
    private let scanCaches: ScanCachesUseCase

    var groups: [CacheGroup] = []
    var entries: [String: CacheEntry] = [:]
    var checked: Set<String> = []
    var expanded: Set<CacheCategory> = []
    var report: CacheReport?
    var isScanning = false
    var scanError: String?
    var hasScanned = false

    private var scanTask: Task<Void, Never>?

    init(scanCaches: ScanCachesUseCase) {
        self.scanCaches = scanCaches
    }

    func scanIfNeeded() {
        guard !hasScanned, !isScanning else { return }
        scan()
    }

    func scan() {
        scanTask?.cancel()
        groups = []
        entries = [:]
        checked = []
        report = nil
        scanError = nil
        isScanning = true
        hasScanned = true

        scanTask = Task { [weak self] in
            guard let self else { return }
            let (stream, continuation) = AsyncStream.makeStream(of: CacheGroup.self)
            let consumer = Task { @MainActor [weak self] in
                for await group in stream {
                    self?.append(group)
                }
            }
            do {
                let finished = try await self.scanCaches.execute { continuation.yield($0) }
                continuation.finish()
                await consumer.value
                guard !Task.isCancelled else { return }
                self.report = finished
            } catch {
                continuation.finish()
                await consumer.value
                guard !Task.isCancelled else { return }
                self.scanError = error.localizedDescription
            }
            self.isScanning = false
        }
    }

    private func append(_ group: CacheGroup) {
        guard !group.entries.isEmpty else { return }
        if expanded.isEmpty {
            expanded.insert(group.category)
        }
        groups.append(group)
        for entry in group.entries {
            entries[entry.path] = entry
            if entry.safety == .safe {
                checked.insert(entry.path)
            }
        }
    }

    func toggleExpanded(_ category: CacheCategory) {
        if expanded.contains(category) {
            expanded.remove(category)
        } else {
            expanded.insert(category)
        }
    }

    func toggleCheck(_ path: String, to on: Bool) {
        if on {
            checked.insert(path)
        } else {
            checked.remove(path)
        }
    }

    func selectAll(where predicate: (CacheEntry) -> Bool) {
        checked.removeAll()
        for (path, entry) in entries where predicate(entry) {
            checked.insert(path)
        }
    }

    var checkedTotal: Int64 {
        checked.reduce(0) { $0 + (entries[$1]?.size ?? 0) }
    }

    var unsafePicked: [CacheEntry] {
        checked.compactMap { entries[$0] }
            .filter { $0.safety != .safe }
            .sorted { $0.size > $1.size }
    }

    func dropDeleted(_ report: DeletionReport) {
        for outcome in report.outcomes where outcome.succeeded {
            checked.remove(outcome.path)
            entries.removeValue(forKey: outcome.path)
        }
        groups = groups.compactMap { group in
            var group = group
            group.entries.removeAll { entries[$0.path] == nil }
            guard !group.entries.isEmpty else { return nil }
            group.totalSize = group.entries.reduce(0) { $0 + $1.size }
            return group
        }
    }
}
