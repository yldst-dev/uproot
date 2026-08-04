import Foundation

struct BundleInfo: Sendable, Equatable {
    var identifier: String = ""
    var name: String = ""
    var displayName: String = ""
    var iconFile: String = ""
    var iconName: String = ""
}

extension BundleInfo: Decodable {
    private enum CodingKeys: String, CodingKey {
        case identifier = "CFBundleIdentifier"
        case name = "CFBundleName"
        case displayName = "CFBundleDisplayName"
        case iconFile = "CFBundleIconFile"
        case iconName = "CFBundleIconName"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        identifier = (try? container.decodeIfPresent(String.self, forKey: .identifier)) ?? ""
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
        displayName = (try? container.decodeIfPresent(String.self, forKey: .displayName)) ?? ""
        iconFile = (try? container.decodeIfPresent(String.self, forKey: .iconFile)) ?? ""
        iconName = (try? container.decodeIfPresent(String.self, forKey: .iconName)) ?? ""
    }
}

enum InfoPlistParser {
    static func parse(plistPath: String) throws -> BundleInfo {
        let data = try Data(contentsOf: URL(fileURLWithPath: plistPath))
        return try PropertyListDecoder().decode(BundleInfo.self, from: data)
    }

    static func parseBundle(appPath: String) throws -> BundleInfo {
        var info: BundleInfo
        if let bundle = Bundle(url: URL(fileURLWithPath: appPath)),
           let dictionary = bundle.infoDictionary,
           dictionary["CFBundleIdentifier"] is String {
            info = BundleInfo(
                identifier: dictionary["CFBundleIdentifier"] as? String ?? "",
                name: dictionary["CFBundleName"] as? String ?? "",
                displayName: dictionary["CFBundleDisplayName"] as? String ?? "",
                iconFile: dictionary["CFBundleIconFile"] as? String ?? "",
                iconName: dictionary["CFBundleIconName"] as? String ?? ""
            )
        } else {
            info = try parse(plistPath: appPath + "/Contents/Info.plist")
        }
        guard !info.identifier.isEmpty else {
            throw CleanerError.noBundleID(appPath)
        }
        if info.name.isEmpty { info.name = info.displayName }
        if info.name.isEmpty {
            var base = (appPath as NSString).lastPathComponent
            if base.hasSuffix(".app") { base = String(base.dropLast(4)) }
            info.name = base
        }
        return info
    }
}
