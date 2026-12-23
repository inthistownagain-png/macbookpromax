import Foundation
import LocalAuthentication
import OpenDirectory

enum Account {
    /// Asks macOS whether this is the login password, so a typo is caught during setup and not
    /// at the lock screen. Blocks briefly, so call it off the main thread.
    static func accepts(password: String) -> Bool {
        guard !password.isEmpty,
              let node = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication)),
              let record = try? node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
        else { return false }
        return (try? record.verifyPassword(password)) != nil
    }

    /// Touch ID or the Mac password, before anything about the saved face or password changes.
    static func confirmOwner(reason: String) async -> Bool {
        let context = LAContext()
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
