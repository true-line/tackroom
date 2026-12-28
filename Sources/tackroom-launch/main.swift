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
    try confirmOwner(reason: "start \(harness.name) with access to its protected folder")

    // These make a program load code that its vendor didn't sign.
    for name in ["NODE_OPTIONS", "BUN_OPTIONS", "BUN_INSPECT", "BUN_INSPECT_PRELOAD"] { unsetenv(name) }

    // Started suspended and checked while running, so the file can't be swapped after the check.
    let child = try spawnSuspended([program.command] + arguments)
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

func spawnSuspended(_ command: [String]) throws -> pid_t {
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_START_SUSPENDED))
    var argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    var child: pid_t = 0
    let result = posix_spawnp(&child, command[0], nil, &attributes, &argv, environ)
    guard result == 0 else {
        throw Failure(description: "Couldn't start \(command[0]): \(String(cString: strerror(result)))")
    }
    return child
}

func requireSigned(_ pid: pid_t, by program: Program) throws {
    let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(program.team)\""
    var requirement: SecRequirement?
    var code: SecCode?
    let attributes = [kSecGuestAttributePid: pid] as CFDictionary
    guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
          SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess,
          let running = code, let required = requirement,
          SecCodeCheckValidity(running, [], required) == errSecSuccess
    else {
        throw Failure(description: "The \"\(program.command)\" on your PATH isn't signed by its vendor "
            + "(team \(program.team)), so Tackroom didn't start it.")
    }
}

do {
    try becomeResponsible()
    exit(try launch(Array(CommandLine.arguments.dropFirst())))
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
