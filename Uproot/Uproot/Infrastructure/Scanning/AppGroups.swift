import Foundation
import Security

struct CodeSignatureGroups: AppGroupProbe {
    static let entitlementKey = "com.apple.security.application-groups"

    func groups(ofBundle path: String) -> [String] {
        var code: SecStaticCode?
        let url = URL(fileURLWithPath: path) as CFURL
        guard SecStaticCodeCreateWithPath(url, [], &code) == errSecSuccess, let code else {
            return []
        }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let dictionary = info as? [String: Any],
              let entitlements = dictionary[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
              let groups = entitlements[Self.entitlementKey] as? [String] else {
            return []
        }
        return groups.filter { !$0.isEmpty }
    }
}
