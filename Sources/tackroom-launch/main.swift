import Foundation
import Security
import TackroomCore
import TackroomSystem

/// Starts one harness with access to its own container.
///
/// macOS judges a program's access by its responsible process. The launcher is its own, opens the one
/// container it is entitled to, and starts the harness as a child, which stays under the launcher.
/// The build signs a copy of this program for each harness.
func launch(_ arguments: [String]) throws -> Int32 {
    let signature = try Signature.current()
    let entitled = Harness.all.filter { signature.groups.contains("\(signature.teamID).\($0.groupSuffix)") }
    guard entitled.count == 1, signature.groups.count == 1, let program = entitled[0].program else {
        throw Failure(description: "This launcher isn't signed for exactly one harness. Run scripts/build.sh.")
    }
    let harness = entitled[0]
    let containers = Containers(signature: signature, home: FileManager.default.homeDirectoryForCurrentUser)
    guard try containers.url(for: harness.groupSuffix, create: false) != nil else {
        throw Failure(description: "\(harness.name) isn't protected yet. Run tackroom protect \(harness.id) first.")
    }
    // These make a program load code that its vendor didn't sign.
    for name in ["NODE_OPTIONS", "BUN_OPTIONS", "BUN_INSPECT", "BUN_INSPECT_PRELOAD"] { unsetenv(name) }

    // Checked first, so nobody is asked to approve something that can't start.
    let path = try find(program.command)
    try requireSignedFile(path, by: program)
    // The arguments decide what the harness does, so the person has to see them.
    // Nothing is started before this: any process could resume a suspended child.
    try confirmOwner(reason: "start \(harness.name) with access to its protected folder. "
        + "Command: \(readable([path] + arguments))")

    // Started suspended and checked again, in case the file was swapped since the first check.
    let child = try spawnSuspended(path, [program.command] + arguments)
    do {
        try requireSigned(child, by: program)
    } catch {
        kill(child, SIGKILL)
        waitpid(child, nil, 0)
        throw error
    }
    // Ctrl-C belongs to the harness.
    signal(SIGINT, SIG_IGN)
    signal(SIGQUIT, SIG_IGN)
    kill(child, SIGCONT)

    var status: Int32 = 0
    while waitpid(child, &status, 0) == -1 && errno == EINTR {}
    let signalNumber = status & 0x7f
    return signalNumber == 0 ? (status >> 8) & 0xff : 128 + signalNumber
}

/// The command as one short line, with a visible mark where something was left out.
func readable(_ command: [String]) -> String {
    let line = command.joined(separator: " ").map { $0.isNewline || $0 == "\t" ? " " : $0 }
        .filter { character in !character.unicodeScalars.contains { $0.properties.generalCategory == .control
            || $0.properties.generalCategory == .format } }
    let limit = 200
    return line.count <= limit ? String(line)
        : String(line.prefix(limit)) + "… and \(line.count - limit) more characters"
}

/// The first executable with this name on PATH. Relative PATH entries are ignored.
func find(_ command: String) throws -> String {
    let folders = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
    for folder in folders where folder.hasPrefix("/") {
        let path = "\(folder)/\(command)"
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue,
           FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
    }
    throw Failure(description: "Couldn't find \"\(command)\" on your PATH.")
}

func spawnSuspended(_ path: String, _ command: [String]) throws -> pid_t {
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_START_SUSPENDED))
    var argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    var child: pid_t = 0
    let result = posix_spawn(&child, path, nil, &attributes, &argv, environ)
    guard result == 0 else {
        throw Failure(description: "Couldn't start \(path): \(String(cString: strerror(result)))")
    }
    return child
}

func requireSignedFile(_ path: String, by program: Program) throws {
    let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let file = code,
          SecStaticCodeCheckValidity(file, [], try requirement(for: program)) == errSecSuccess
    else { throw notSigned(program) }
}

func requireSigned(_ pid: pid_t, by program: Program) throws {
    var code: SecCode?
    let attributes = [kSecGuestAttributePid: pid] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let running = code,
          SecCodeCheckValidity(running, [], try requirement(for: program)) == errSecSuccess
    else { throw notSigned(program) }
}

func requirement(for program: Program) throws -> SecRequirement {
    let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(program.team)\""
    var requirement: SecRequirement?
    guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
          let requirement else { throw notSigned(program) }
    return requirement
}

func notSigned(_ program: Program) -> Failure {
    Failure(description: "The \"\(program.command)\" on your PATH isn't signed by its vendor "
        + "(team \(program.team)), so Tackroom didn't start it.")
}

do {
    try becomeResponsible()
    exit(try launch(Array(CommandLine.arguments.dropFirst())))
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
