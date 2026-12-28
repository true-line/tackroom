import Foundation
import TackroomCore

let usage = """
Moves AI harness dot folders into macOS group containers.

  tackroom list                 Show each harness and whether its folders are protected
  tackroom protect <harness>    Move its folders into a container and link to them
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

func openStable(_ id: String) throws -> Stable {
    guard let harness = Harness.find(id) else {
        let known = Harness.all.map(\.id).joined(separator: ", ")
        throw Failure(description: "Unknown harness \"\(id)\". Known: \(known)")
    }
    let containers = Containers(signature: try Signature.current(), home: home)
    let container = try containers.url(for: harness.groupSuffix, create: true)
    return Stable(harness: harness, home: home, container: container, openBy: processesUsing)
}

func run(_ arguments: [String]) throws {
    switch (arguments.first, arguments.count) {
    case ("list", 1):
        list()
    case ("protect", 2):
        let stable = try openStable(arguments[1])
        try stable.protect()
        print("""
        \(stable.harness.name) is protected, and can't read its folder until you give it access:
          1. Open System Settings > Privacy & Security > Files & Folders.
          2. Find or add \(stable.harness.name), then add this folder:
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
    case (nil, _), ("help", _), ("--help", _), ("-h", _):
        print(usage)
    default:
        throw Failure(description: usage)
    }
}

do {
    try becomeResponsible()
    try run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
