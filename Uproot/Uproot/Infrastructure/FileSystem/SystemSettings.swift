import AppKit
import Foundation

struct SystemSettings: SettingsOpener, AccessProbe {
    static let fullDiskAccessPane = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"

    let policy: PathPolicy

    func openFullDiskAccess() async throws {
        guard let url = URL(string: Self.fullDiskAccessPane) else {
            throw CleanerError.settingsOpenFailed
        }
        let opened = await MainActor.run { NSWorkspace.shared.open(url) }
        if !opened {
            throw CleanerError.settingsOpenFailed
        }
    }

    func executable() -> String {
        Bundle.main.bundlePath
    }

    func hasFullDiskAccess() -> Bool {
        policy.hasFullDiskAccess()
    }
}
