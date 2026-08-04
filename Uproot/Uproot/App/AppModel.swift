import Foundation
import Observation

enum MainTab: String, CaseIterable, Identifiable {
    case apps
    case caches

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apps: String(localized: "App Cleaner")
        case .caches: String(localized: "Cache Cleaner")
        }
    }

    var systemImage: String {
        switch self {
        case .apps: "macwindow.badge.plus"
        case .caches: "internaldrive"
        }
    }
}

@MainActor
@Observable
final class AppModel {
    let policy: PathPolicy
    let appsModel: AppsViewModel
    let cachesModel: CachesViewModel
    let deletion: DeletionController
    let fullDiskAccess: FullDiskAccessUseCase
    let icons = IconStore()

    var tab: MainTab {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: "tab") }
    }

    var access = AccessStatus(granted: false)
    var accessSheetPresented = false
    var accessOpenError: String?

    init() {
        let policy = PathPolicy.live
        self.policy = policy

        let catalog = AppCatalog(policy: policy)
        self.appsModel = AppsViewModel(
            scanApps: ScanAppsUseCase(apps: catalog),
            scanResiduals: ScanResidualsUseCase(apps: catalog, residuals: ResidualScanner(policy: policy))
        )
        self.cachesModel = CachesViewModel(
            scanCaches: ScanCachesUseCase(apps: catalog, caches: CacheScanner(policy: policy))
        )
        self.deletion = DeletionController {
            DeleteFilesUseCase(
                inspector: FileInspector(policy: policy),
                remover: TrashRemover(policy: policy),
                recorder: try DeletionJournal(policy: policy)
            )
        }

        let settings = SystemSettings(policy: policy)
        self.fullDiskAccess = FullDiskAccessUseCase(settings: settings, probe: settings)
        self.tab = MainTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .apps
        refreshAccess()
    }

    func refreshAccess() {
        access = fullDiskAccess.status()
    }

    func requestAccess() async {
        accessOpenError = nil
        do {
            access = try await fullDiskAccess.request()
        } catch {
            accessOpenError = (error as? CleanerError)?.errorDescription ?? error.localizedDescription
        }
    }

    func refreshAfterDelete() async {
        deletion.close()
        await appsModel.load()
        await appsModel.runScan()
    }
}
