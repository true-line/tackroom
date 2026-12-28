import Foundation
import Security

public struct Failure: Error, CustomStringConvertible {
    public let description: String

    public init(description: String) { self.description = description }
}

/// What this executable's own code signature allows.
public struct Signature {
    public let teamID: String
    public let groups: Set<String>

    public static func current() throws -> Signature {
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
public struct Containers {
    let signature: Signature
    let home: URL

    public init(signature: Signature, home: URL) {
        self.signature = signature
        self.home = home
    }

    /// Returns nil if the container doesn't exist and `create` is false.
    public func url(for groupSuffix: String, create: Bool) throws -> URL? {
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
