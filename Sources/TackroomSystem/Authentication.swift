import Foundation
import LocalAuthentication

/// Asks for Touch ID or the login password.
///
/// Restoring and running a harness both give a program access to credentials, so another program must
/// not be able to do either without the person at the Mac agreeing.
public func confirmOwner(reason: String) throws {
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
        throw Failure(description: "Not confirmed, so nothing was done. \(message)")
    }
}
