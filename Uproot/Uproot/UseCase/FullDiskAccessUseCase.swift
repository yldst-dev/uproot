import Foundation

struct FullDiskAccessUseCase: Sendable {
    let settings: any SettingsOpener
    let probe: any AccessProbe

    func status() -> AccessStatus {
        AccessStatus(granted: probe.hasFullDiskAccess(), executable: settings.executable())
    }

    func request() async throws -> AccessStatus {
        var current = status()
        if current.granted {
            return current
        }
        try await settings.openFullDiskAccess()
        current.opened = true
        return current
    }
}
