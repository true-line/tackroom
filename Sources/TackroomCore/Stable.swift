import Foundation

public enum FolderState: Equatable, Sendable {
    /// The harness has no such folder.
    case missing
    /// A real folder in the home directory, readable by anything running as the user.
    case exposed
    /// The data is in the container and the link points to it.
    case protected
    /// The data is in the container but the link is gone.
    case unlinked
    /// The data is in the container and a real folder has reappeared in the home directory.
    case conflict
    /// The link points into the container but the data is gone.
    case broken
    /// A link that Tackroom did not make.
    case linkedElsewhere(String)
    /// Something other than a folder or a link.
    case notAFolder
}

public enum StableError: Error, Equatable, CustomStringConvertible {
    case refused(path: String, state: FolderState)
    case inUse(path: String, pids: [String])
    case nothingToDo(String)
    case system(operation: String, path: String, message: String)

    public var description: String {
        switch self {
        case let .refused(path, .conflict):
            return """
            \(path) is a real folder again, and older data is still in the container. \
            Something probably recreated it, so it may hold newer credentials. \
            Move it aside, then run protect again to restore the link, or restore to move the older data back.
            """
        case let .refused(path, .linkedElsewhere(target)):
            return "\(path) is already a link to \(target). Put the real folder back first."
        case let .refused(path, .broken):
            return "\(path) points into the container, but the data is not there. Nothing was changed."
        case let .refused(path, .notAFolder):
            return "\(path) is not a folder."
        case let .refused(path, state):
            return "\(path) can't be moved from its current state (\(state))."
        case let .inUse(path, pids):
            return "\(path) is in use by process \(pids.joined(separator: ", ")). Quit the harness and try again."
        case let .nothingToDo(name):
            return "\(name) has no folder to move."
        case let .system(operation, path, message):
            return "Couldn't \(operation) \(path): \(message)"
        }
    }
}

/// Moves one harness's folders between the home directory and its container.
///
/// State is read from the file system every time, so there is no record to fall out of date and an
/// interrupted run can be finished by running the same command again.
public struct Stable {
    public let harness: Harness
    let home: URL
    public let container: URL?
    let openBy: (URL) -> [String]
    private let fm = FileManager.default

    /// - Parameters:
    ///   - container: nil when the container does not exist yet, which is enough to read state.
    ///   - openBy: returns the IDs of processes with files open below a folder.
    public init(harness: Harness, home: URL, container: URL?, openBy: @escaping (URL) -> [String] = { _ in [] }) {
        self.harness = harness
        self.home = home
        self.container = container
        self.openBy = openBy
    }

    public func state(of folder: String) -> FolderState {
        let stored = storedURL(folder).map { fileType($0) == .typeDirectory } ?? false
        let original = homeURL(folder)
        switch fileType(original) {
        case nil:
            return stored ? .unlinked : .missing
        case .typeDirectory?:
            return stored ? .conflict : .exposed
        case .typeSymbolicLink?:
            let target = (try? fm.destinationOfSymbolicLink(atPath: original.path)) ?? ""
            guard target == storedURL(folder)?.path else { return .linkedElsewhere(target) }
            return stored ? .protected : .broken
        default:
            return .notAFolder
        }
    }

    /// Moves every exposed folder into the container and leaves a link in its place.
    public func protect() throws {
        let states = harness.folders.map { ($0, state(of: $0)) }
        for (folder, state) in states {
            switch state {
            case .missing, .protected, .unlinked: continue
            case .exposed: try requireIdle(homeURL(folder))
            default: throw StableError.refused(path: homeURL(folder).path, state: state)
            }
        }
        guard states.contains(where: { $0.1 != .missing }) else {
            throw StableError.nothingToDo(harness.name)
        }

        for (folder, state) in states where state == .exposed || state == .unlinked {
            guard let stored = storedURL(folder) else { continue }
            let original = homeURL(folder)
            if state == .exposed {
                try makeEscapingLinksAbsolute(in: original)
                try createDirectory(stored.deletingLastPathComponent())
                try move(original, to: stored)
            }
            do {
                try createDirectory(original.deletingLastPathComponent())
                try link(original, to: stored)
            } catch {
                if state == .exposed { try move(stored, to: original) }
                throw error
            }
        }
    }

    /// Throws if restore would refuse. Call it before asking the person to approve a restore.
    public func checkRestore() throws {
        let states = harness.folders.map { ($0, state(of: $0)) }
        for (folder, state) in states {
            switch state {
            case .missing, .exposed: continue
            case .protected, .unlinked:
                if let stored = storedURL(folder) { try requireIdle(stored) }
            default: throw StableError.refused(path: homeURL(folder).path, state: state)
            }
        }
        guard states.contains(where: { $0.1 == .protected || $0.1 == .unlinked }) else {
            throw StableError.nothingToDo(harness.name)
        }
    }

    /// Moves every stored folder back to the home directory.
    public func restore() throws {
        // Checked again here because a file can be opened while the person is approving.
        try checkRestore()
        let states = harness.folders.map { ($0, state(of: $0)) }
        for (folder, state) in states where state == .protected || state == .unlinked {
            guard let stored = storedURL(folder) else { continue }
            let original = homeURL(folder)
            if state == .protected {
                try attempt("remove the link at", original) { try fm.removeItem(at: original) }
            }
            do {
                try createDirectory(original.deletingLastPathComponent())
                try move(stored, to: original)
            } catch {
                if state == .protected { try link(original, to: stored) }
                throw error
            }
        }
    }

    // MARK: - Paths

    func homeURL(_ folder: String) -> URL { home.appendingPathComponent(folder) }

    func storedURL(_ folder: String) -> URL? {
        container?.appendingPathComponent("home").appendingPathComponent(folder)
    }

    /// The type of the item itself, without following a link.
    private func fileType(_ url: URL) -> FileAttributeType? {
        (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }

    // MARK: - File operations

    private func requireIdle(_ url: URL) throws {
        let pids = openBy(url)
        if !pids.isEmpty { throw StableError.inUse(path: url.path, pids: pids) }
    }

    /// A rename, not a copy: it is atomic and leaves no second set of credentials behind.
    private func move(_ source: URL, to destination: URL) throws {
        if rename(source.path, destination.path) != 0 {
            throw StableError.system(
                operation: "move", path: source.path, message: String(cString: strerror(errno)))
        }
    }

    private func link(_ url: URL, to target: URL) throws {
        try attempt("create a link at", url) {
            try fm.createSymbolicLink(atPath: url.path, withDestinationPath: target.path)
        }
    }

    private func createDirectory(_ url: URL) throws {
        try attempt("create", url) { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
    }

    private func attempt(_ operation: String, _ url: URL, _ body: () throws -> Void) throws {
        do { try body() } catch {
            throw StableError.system(operation: operation, path: url.path, message: error.localizedDescription)
        }
    }

    /// Links such as `skills/x -> ../../.agents/skills/x` would break once the folder moves. Rewriting
    /// them first keeps them valid in both places, so an interruption here does no harm.
    private func makeEscapingLinksAbsolute(in root: URL) throws {
        guard let paths = fm.enumerator(atPath: root.path) else { return }
        for case let relative as String in paths {
            let item = root.appendingPathComponent(relative)
            guard fileType(item) == .typeSymbolicLink,
                  let target = try? fm.destinationOfSymbolicLink(atPath: item.path),
                  !target.hasPrefix("/") else { continue }
            let absolute = Self.resolve(target, from: item.deletingLastPathComponent().path)
            if absolute == root.path || absolute.hasPrefix(root.path + "/") { continue }

            let replacement = item.deletingLastPathComponent()
                .appendingPathComponent(".tackroom-\(UUID().uuidString)")
            try link(replacement, to: URL(fileURLWithPath: absolute))
            do { try move(replacement, to: item) } catch {
                try? fm.removeItem(at: replacement)
                throw error
            }
        }
    }

    static func resolve(_ target: String, from directory: String) -> String {
        var parts = directory.split(separator: "/")
        for part in target.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": _ = parts.popLast()
            default: parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }
}
