import AppKit
import Foundation
import Observation

enum SortKey: String, CaseIterable {
    case name
    case size
    case installed

    var title: String {
        switch self {
        case .name: String(localized: "name")
        case .size: String(localized: "size")
        case .installed: String(localized: "added")
        }
    }

    var defaultDirection: SortDirection {
        self == .name ? .ascending : .descending
    }
}

enum SortDirection: String {
    case ascending = "asc"
    case descending = "desc"

    var flipped: SortDirection {
        self == .ascending ? .descending : .ascending
    }
}

struct CategorySlice: Equatable, Sendable {
    let category: ResidualCategory
    let size: Int64
}

@MainActor
@Observable
final class AppsViewModel {
    private let scanApps: ScanAppsUseCase
    private let scanResiduals: ScanResidualsUseCase
    private let defaults: UserDefaults

    var apps: [InstalledApp] = []
    var loadError: String?
    var isLoading = false
    var filter = ""
    var sortKey: SortKey
    var sortDirection: SortDirection
    private(set) var selected: [String]
    var results: [ScanResult] = []
    var files: [String: ResidualFile] = [:]
    var checked: Set<String> = []
    var isScanning = false
    var scanError: String?

    private var debounceTask: Task<Void, Never>?
    private var scanToken = 0

    init(scanApps: ScanAppsUseCase, scanResiduals: ScanResidualsUseCase, defaults: UserDefaults = .standard) {
        self.scanApps = scanApps
        self.scanResiduals = scanResiduals
        self.defaults = defaults
        let storedKey = SortKey(rawValue: defaults.string(forKey: "sortKey") ?? "") ?? .name
        self.sortKey = storedKey
        self.sortDirection = SortDirection(rawValue: defaults.string(forKey: "sortDir") ?? "")
            ?? storedKey.defaultDirection
        self.selected = defaults.stringArray(forKey: "selectedApps") ?? []
    }

    func load() async {
        isLoading = true
        loadError = nil
        do {
            apps = try await scanApps.execute()
            let known = Set(apps.map(\.path))
            selected.removeAll { !known.contains($0) }
            persistSelection()
            scheduleScan()
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    var visibleApps: [InstalledApp] {
        let term = filter.trimmingCharacters(in: .whitespaces).lowercased()
        let matched = term.isEmpty
            ? apps
            : apps.filter {
                $0.name.lowercased().contains(term) || $0.bundleID.lowercased().contains(term)
            }
        return sorted(matched)
    }

    private func sorted(_ list: [InstalledApp]) -> [InstalledApp] {
        let factor = sortDirection == .ascending ? 1.0 : -1.0
        func byName(_ a: InstalledApp, _ b: InstalledApp) -> ComparisonResult {
            a.name.localizedStandardCompare(b.name)
        }
        return list.sorted { a, b in
            var delta: Double = 0
            switch sortKey {
            case .size:
                delta = Double(a.size - b.size)
            case .installed:
                delta = (a.installedAt?.timeIntervalSince1970 ?? 0) - (b.installedAt?.timeIntervalSince1970 ?? 0)
            case .name:
                delta = Double(byName(a, b).rawValue)
            }
            if delta != 0 { return delta * factor < 0 }
            if sortKey == .name { return false }
            return byName(a, b) == .orderedAscending
        }
    }

    func setSort(_ key: SortKey) {
        if sortKey == key {
            sortDirection = sortDirection.flipped
        } else {
            sortKey = key
            sortDirection = key.defaultDirection
        }
        defaults.set(sortKey.rawValue, forKey: "sortKey")
        defaults.set(sortDirection.rawValue, forKey: "sortDir")
    }

    func isSelected(_ path: String) -> Bool {
        selected.contains(path)
    }

    func toggleApp(_ path: String) {
        if let index = selected.firstIndex(of: path) {
            selected.remove(at: index)
        } else {
            selected.append(path)
        }
        persistSelection()
        scheduleScan()
    }

    private func persistSelection() {
        defaults.set(selected, forKey: "selectedApps")
    }

    func clearSelection() {
        guard !selected.isEmpty else { return }
        selected.removeAll()
        persistSelection()
        scheduleScan()
    }

    func scheduleScan() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            await self?.runScan()
        }
    }

    func runScan() async {
        let paths = selected
        scanToken += 1
        let token = scanToken

        if paths.isEmpty {
            results = []
            files = [:]
            checked = []
            scanError = nil
            isScanning = false
            return
        }

        isScanning = true
        scanError = nil
        do {
            let data = try await scanResiduals.execute(appPaths: paths)
            guard token == scanToken else { return }
            results = data
            var nextFiles: [String: ResidualFile] = [:]
            var nextChecked = Set<String>()
            for result in data {
                for file in result.residuals {
                    nextFiles[file.path] = file
                    if !file.protected {
                        nextChecked.insert(file.path)
                    }
                }
            }
            files = nextFiles
            checked = nextChecked
        } catch {
            guard token == scanToken else { return }
            results = []
            files = [:]
            checked = []
            scanError = error.localizedDescription
        }
        isScanning = false
    }

    func setAllChecks(_ on: Bool) {
        checked.removeAll()
        guard on else { return }
        for (path, file) in files where !file.protected {
            checked.insert(path)
        }
    }

    func toggleCheck(_ path: String, to on: Bool) {
        if on {
            checked.insert(path)
        } else {
            checked.remove(path)
        }
    }

    var checkedTotal: Int64 {
        checked.reduce(0) { $0 + (files[$1]?.size ?? 0) }
    }

    var categoryTotals: [CategorySlice] {
        var totals: [ResidualCategory: Int64] = [:]
        for path in checked {
            guard let file = files[path] else { continue }
            totals[file.category, default: 0] += file.size
        }
        return ResidualCategory.meterOrder.compactMap { category in
            guard let size = totals[category], size > 0 else { return nil }
            return CategorySlice(category: category, size: size)
        }
    }

    var runningCheckedApps: [(name: String, bundleID: String)] {
        var out: [(String, String)] = []
        for result in results {
            guard let bundle = result.residuals.first(where: { $0.category == .bundle }) else { continue }
            guard checked.contains(bundle.path), !result.bundleID.isEmpty else { continue }
            if !NSRunningApplication.runningApplications(withBundleIdentifier: result.bundleID).isEmpty {
                out.append((result.appName, result.bundleID))
            }
        }
        return out
    }

    func quitRunningApps(_ bundleIDs: [String]) async {
        for id in bundleIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                app.terminate()
            }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            let stillRunning = bundleIDs.contains {
                !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
            }
            if !stillRunning { return }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    func dropDeleted(_ report: DeletionReport) {
        for outcome in report.outcomes where outcome.succeeded {
            checked.remove(outcome.path)
        }
    }
}
