import Foundation
import Security

struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// What this executable's own code signature allows.
struct Signature {
    let teamID: String
    let groups: Set<String>

    static func current() throws -> Signature {
        var codeRef: SecCode?
        var staticRef: SecStaticCode?
        var infoRef: CFDictionary?
        guard SecCodeCopySelf([], &codeRef) == errSecSuccess, let code = codeRef,
              SecCodeCopyStaticCode(code, [], &staticRef) == errSecSuccess, let staticCode = staticRef,
              SecCodeCopySigningInformation(
                staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any],
              let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String
        else {
            throw Failure(description: "This build isn't signed with a Developer ID or Apple Development "
                + "certificate, so macOS won't give it containers. Run scripts/build.sh.")
        }
        let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        let groups = entitlements?["com.apple.security.application-groups"] as? [String] ?? []
        return Signature(teamID: teamID, groups: Set(groups))
    }
}

/// Finds a harness's group container.
struct Containers {
    let signature: Signature
    let home: URL

    /// Returns nil if the container doesn't exist and `create` is false.
    func url(for groupSuffix: String, create: Bool) throws -> URL? {
        let group = "\(signature.teamID).\(groupSuffix)"
        guard signature.groups.contains(group) else {
            throw Failure(description: "This build isn't entitled to \(group). Run scripts/build.sh.")
        }
        let expected = home.appendingPathComponent("Library/Group Containers/\(group)")
        if !create && !FileManager.default.fileExists(atPath: expected.path) { return nil }
        // macOS only skips its consent prompt for containers located through this call.
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw Failure(description: "macOS didn't return a container for \(group).")
        }
        if create {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }
}
