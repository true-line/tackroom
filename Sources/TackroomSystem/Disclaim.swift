import Foundation
import MachO

private let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

/// Makes this executable its own responsible process, restarting it if it isn't already.
///
/// macOS gives the responsible process access to a container when the container is looked up. Without
/// this, that is whichever app launched tackroom, so a harness would gain access.
///
/// Both calls are private API. The result is read back from the system, not from a flag the launcher
/// could set, and anything unexpected stops the program.
public func becomeResponsible() throws {
    typealias GetResponsible = @convention(c) (pid_t) -> pid_t
    typealias SetDisclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    guard let getSymbol = dlsym(rtldDefault, "responsibility_get_pid_responsible_for_pid"),
          let setSymbol = dlsym(rtldDefault, "responsibility_spawnattrs_setdisclaim")
    else {
        throw Failure(description: "This macOS version doesn't let Tackroom separate itself from the app "
            + "that launched it. Nothing was changed.")
    }
    let marker = "TACKROOM_RESTARTED"
    if unsafeBitCast(getSymbol, to: GetResponsible.self)(getpid()) == getpid() {
        // Don't pass it on to a harness.
        unsetenv(marker)
        return
    }

    // The marker only stops an endless restart. Setting it can't skip the check above.
    guard getenv(marker) == nil else {
        throw Failure(description: "Tackroom couldn't separate itself from the app that launched it. "
            + "Nothing was changed.")
    }

    var size: UInt32 = 0
    _ = _NSGetExecutablePath(nil, &size)
    var path = [CChar](repeating: 0, count: Int(size))
    var attributes: posix_spawnattr_t?
    guard _NSGetExecutablePath(&path, &size) == 0,
          posix_spawnattr_init(&attributes) == 0,
          posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETEXEC)) == 0,
          unsafeBitCast(setSymbol, to: SetDisclaim.self)(&attributes, 1) == 0,
          setenv(marker, "1", 1) == 0
    else {
        throw Failure(description: "Couldn't prepare to restart Tackroom.")
    }
    let result = posix_spawn(nil, path, nil, &attributes, CommandLine.unsafeArgv, environ)
    throw Failure(description: "Couldn't restart Tackroom: \(String(cString: strerror(result)))")
}
