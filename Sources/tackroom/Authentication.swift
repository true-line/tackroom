import Foundation
import LocalAuthentication

/// Asks for Touch ID or the login password.
///
/// Restore puts credentials back where anything can read them, so a harness must not be able to run
/// it without the person at the Mac agreeing.
func confirmOwner(reason: String) throws {
    let context = LAContext()
    let done = DispatchSemaphore(value: 0)
    var failure: Error?
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { _, error in
        failure = error
        done.signal()
    }
    done.wait()
    if let failure {
        throw Failure(description: "Not confirmed, so nothing was changed. \(failure.localizedDescription)")
    }
}
