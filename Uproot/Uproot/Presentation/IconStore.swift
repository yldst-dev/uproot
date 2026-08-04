import AppKit
import Observation

@MainActor
@Observable
final class IconStore {
    private var images: [String: NSImage] = [:]
    private var pending: Set<String> = []

    func image(for bundleID: String) -> NSImage? {
        images[bundleID]
    }

    func load(bundleID: String, path: String) async {
        guard !bundleID.isEmpty, images[bundleID] == nil, !pending.contains(bundleID) else {
            return
        }
        pending.insert(bundleID)
        await Task.yield()
        let image = NSWorkspace.shared.icon(forFile: path)
        images[bundleID] = image
        pending.remove(bundleID)
    }
}
