import Foundation

/// Listens for a system-wide notification even while the app is in the background. The usual
/// block-based observer may hold these back until the app is active, which is never the case
/// at the lock screen.
final class DistributedObserver: NSObject, @unchecked Sendable {
    private let action: @MainActor () -> Void

    init(_ name: String, action: @escaping @MainActor () -> Void) {
        self.action = action
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(received), name: Notification.Name(name), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    func cancel() { DistributedNotificationCenter.default().removeObserver(self) }

    @objc private func received(_ notification: Notification) {
        Task { @MainActor in action() }
    }
}
