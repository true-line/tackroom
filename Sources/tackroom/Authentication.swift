import Foundation
import LocalAuthentication

/// Asks for Touch ID or the login password.
///
/// Restore puts credentials back where anything can read them, so a harness must not be able to run
/// it without the person at the Mac agreeing.
func confirmOwner(reason: String) throws {
    let context = LAContext()
    let done = DispatchSemaphore(value: 0)
    var confirmed = false
    var message = ""
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, error in
        confirmed = success
        message = error?.localizedDescription ?? ""
        done.signal()
    }
    done.wait()
    guard confirmed else {
        throw Failure(description: "Not confirmed, so nothing was changed. \(message)")
    }
}
