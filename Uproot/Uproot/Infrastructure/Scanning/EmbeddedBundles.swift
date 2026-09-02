import Foundation

enum EmbeddedBundles {
    static let maxDepth = 2

    struct Location: Sendable {
        let directory: String
        let suffixes: [String]
    }

    static let locations: [Location] = [
        Location(directory: "Contents/PlugIns", suffixes: [".appex"]),
        Location(directory: "Contents/XPCServices", suffixes: [".xpc"]),
        Location(directory: "Contents/Library/LoginItems", suffixes: [".app"]),
        Location(directory: "Contents/Helpers", suffixes: [".app"]),
        Location(directory: "Contents/MacOS", suffixes: [".app"]),
        Location(directory: "Contents/Frameworks", suffixes: [".app"]),
    ]

    static func identifiers(inBundle bundlePath: String, depth: Int = 0) -> [String] {
        guard depth <= maxDepth else { return [] }
        var out: [String] = []
        var seen = Set<String>()
        for nested in nestedBundles(inBundle: bundlePath) {
            if let identifier = identifier(ofBundle: nested), seen.insert(identifier).inserted {
                out.append(identifier)
            }
            for identifier in identifiers(inBundle: nested, depth: depth + 1) where seen.insert(identifier).inserted {
                out.append(identifier)
            }
        }
        return out
    }

    static func nestedBundles(inBundle bundlePath: String) -> [String] {
        var out: [String] = []
        for location in locations {
            let directory = bundlePath + "/" + location.directory
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
                continue
            }
            for name in names.sorted() where location.suffixes.contains(where: { name.hasSuffix($0) }) {
                let nested = directory + "/" + name
                guard DiskMetrics.isDirectory(nested) else { continue }
                out.append(nested)
            }
        }
        return out
    }

    static func identifier(ofBundle bundlePath: String) -> String? {
        for relative in ["/Contents/Info.plist", "/Info.plist"] {
            guard let info = try? InfoPlistParser.parse(plistPath: bundlePath + relative) else { continue }
            if !info.identifier.isEmpty {
                return info.identifier
            }
        }
        return nil
    }
}
