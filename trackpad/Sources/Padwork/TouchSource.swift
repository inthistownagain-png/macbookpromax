import CMultitouch
import Foundation
import PadCore

/// Delivers finger positions on the main thread.
@MainActor
final class TouchSource {
    static let shared = TouchSource()
    var onFrame: ((TouchFrame) -> Void)?

    func start() -> Int {
        Int(PadMultitouchStart(forwardFrame))
    }

    func stop() { PadMultitouchStop() }
    var devicesChanged: Bool { PadMultitouchDevicesChanged() }
}

/// Runs on the framework's own thread, so it must stay outside the main actor.
/// The buffer is only valid until this returns.
private func forwardFrame(device: Int32, aspect: Double, touches: UnsafePointer<PadRawTouch>?, count: Int32) {
    let fingers = (0..<Int(count)).compactMap { index -> PadTouch? in
        guard let touch = touches?[index], PadRawTouchIsDown(touch) else { return nil }
        let position = touch.normalized.position
        return PadTouch(id: Int(touch.identifier), position: PadPoint(Double(position.x), Double(position.y)))
    }
    let frame = TouchFrame(device: Int(device), aspect: aspect, touches: fingers)
    DispatchQueue.main.async {
        MainActor.assumeIsolated { TouchSource.shared.onFrame?(frame) }
    }
}
