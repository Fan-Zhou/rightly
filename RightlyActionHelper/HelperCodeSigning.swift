import Foundation
import RightlyCore
import Security

enum HelperCodeSigning {
    static func clientRequirement() -> String? {
        var runningCode: SecCode?
        var staticCode: SecStaticCode?
        var signingInfo: CFDictionary?
        let flags = SecCSFlags()
        guard SecCodeCopySelf(flags, &runningCode) == errSecSuccess, let runningCode,
              SecCodeCheckValidity(runningCode, flags, nil) == errSecSuccess,
              SecCodeCopyStaticCode(runningCode, flags, &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation),
                                            &signingInfo) == errSecSuccess,
              let info = signingInfo as? [String: Any],
              let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String,
              teamID.utf8.count == 10,
              teamID.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) }) else { return nil }

        let requirement = """
            anchor apple generic and certificate leaf[subject.OU] = "\(teamID)" and \
            (identifier "\(RightlyConstants.hostAppBundleID)" or identifier "\(RightlyConstants.finderExtensionBundleID)")
            """
        return requirement
    }
}
