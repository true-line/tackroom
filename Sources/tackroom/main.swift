import Foundation
import TackroomCore
import TackroomSystem

let usage = """
Moves AI harness dot folders into macOS group containers.

  tackroom list                 Show each harness and whether its folders are protected
  tackroom protect <harness>    Move its folders into a container and link to them
  tackroom run <harness> [...]  Start its command with access to its folders, after Touch ID
  tackroom restore <harness>    Move its folders back, after Touch ID or your password

Quit the harness before you protect or restore it.
"""

let home = FileManager.default.homeDirectoryForCurrentUser

func processesUsing(_ folder: URL) -> [String] {
    let lsof = Process()
    let output = Pipe()
    lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    lsof.arguments = ["-t", "+D", folder.path]
    lsof.standardOutput = output
    lsof.standardError = FileHandle.nullDevice
    guard (try? lsof.run()) != nil else { return [] }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    lsof.waitUntilExit()
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
}

func describe(_ state: FolderState) -> String {
    switch state {
    case .missing: return "not found"
    case .exposed: return "exposed"
    case .protected: return "protected"
    case .unlinked: return "link missing, run protect to fix"
    case .conflict: return "conflict, folder was recreated"
    case .broken: return "broken, container data missing"
    case .linkedElsewhere(let target): return "linked to \(target)"
    case .notAFolder: return "not a folder"
    }
}

func list() {
    let containers = (try? Signature.current()).map { Containers(signature: $0, home: home) }
    if containers == nil {
        print("Unsigned build: container contents can't be checked.\n")
    }
    for harness in Harness.all {
        let container = try? containers?.url(for: harness.groupSuffix, create: false)
        let stable = Stable(harness: harness, home: home, container: container)
        for folder in harness.folders {
            let state = stable.state(of: folder)
            if state == .missing { continue }
            let id = harness.id.padding(toLength: 13, withPad: " ", startingAt: 0)
            let path = "~/\(folder)".padding(toLength: 26, withPad: " ", startingAt: 0)
            print("\(id)\(path)\(describe(state))")
        }
    }
}

func find(_ id: String) throws -> Harness {
    guard let harness = Harness.find(id) else {
        let known = Harness.all.map(\.id).joined(separator: ", ")
        throw Failure(description: "Unknown harness \"\(id)\". Known: \(known)")
    }
    return harness
}

func openStable(_ id: String) throws -> Stable {
    let harness = try find(id)
    let containers = Containers(signature: try Signature.current(), home: home)
    let container = try containers.url(for: harness.groupSuffix, create: true)
    return Stable(harness: harness, home: home, container: container, openBy: processesUsing)
}

/// Replaces this process with the harness's own launcher.
///
/// tackroom itself can open every container, so it must never start a harness. Each launcher is signed
/// with access to one.
func startLauncher(_ id: String, _ arguments: [String]) throws -> Never {
    let harness = try find(id)
    guard harness.program != nil else {
        throw Failure(description: "\(harness.name) has no signed command line program that Tackroom can start.")
    }
    guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
        throw Failure(description: "Couldn't find Tackroom's own folder.")
    }
    let launcher = executable.deletingLastPathComponent()
        .appendingPathComponent("launchers/tackroom-\(harness.id)").path
    var argv: [UnsafeMutablePointer<CChar>?] = ([launcher] + arguments).map { strdup($0) } + [nil]
    execv(launcher, &argv)
    throw Failure(description: "Couldn't start \(launcher): \(String(cString: strerror(errno)))")
}

func run(_ arguments: [String]) throws {
    switch (arguments.first, arguments.count) {
    case ("list", 1):
        list()
    case ("protect", 2):
        let stable = try openStable(arguments[1])
        try stable.protect()
        print("\(stable.harness.name) is protected, and can't read its folder until you give it access.")
        if let program = stable.harness.program {
            print("""
              Command line: start it with "tackroom run \(stable.harness.id)" instead of "\(program.command)".
            """)
        }
        print("""
          App: choose this folder once in the app's own Open dialog:
               \(stable.container?.path ?? "")
        """)
        if let note = stable.harness.note { print("Not covered: \(note)") }
    case ("restore", 2):
        let stable = try openStable(arguments[1])
        try stable.checkRestore()
        try confirmOwner(reason: "move \(stable.harness.name)'s folder out of its protected container")
        try stable.restore()
        print("\(stable.harness.name) is back in your home folder and no longer protected.")
    case ("groups", 1):
        // Used by scripts/build.sh to write the entitlements.
        Harness.all.forEach { print($0.groupSuffix) }
    case ("launchers", 1):
        Harness.all.filter { $0.program != nil }.forEach { print($0.id) }
    case (nil, _), ("help", _), ("--help", _), ("-h", _):
        print(usage)
    default:
        throw Failure(description: usage)
    }
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments.first == "run", arguments.count > 1 {
        try startLauncher(arguments[1], Array(arguments.dropFirst(2)))
    }
    try becomeResponsible()
    try run(arguments)
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
