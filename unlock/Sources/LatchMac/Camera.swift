import AVFoundation
import CoreVideo
import Foundation

/// Runs the camera and hands frames to one handler on a background queue. If the handler is
/// busy, frames are dropped. Nothing is recorded.
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Failure: LocalizedError {
        case notAllowed, noCamera, cannotStart
        var errorDescription: String? {
            switch self {
            case .notAllowed: "Camera access is turned off for this app in System Settings."
            case .noCamera: "No built-in or USB camera is available. Is the lid closed?"
            case .cannotStart: "The camera could not be started."
            }
        }
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.facelatch.camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    // Only touched on `queue`.
    private var handler: ((CVPixelBuffer, Double) -> Void)?
    private var generation = 0

    static var isAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    static func askForPermission() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }

    /// Built-in first, then USB. Virtual cameras are refused because any app can feed them a
    /// recording. Phones over Continuity are refused because they can be somewhere else.
    static func trustedDevice() -> AVCaptureDevice? {
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified).devices
        func code(_ s: String) -> Int32 { Int32(bitPattern: s.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }) }
        let usable = found.filter { $0.isConnected && !$0.isSuspended && !$0.isContinuityCamera }
        return usable.first { $0.transportType == code("bltn") }
            ?? usable.first { $0.transportType == code("usb ") }
    }

    func start(_ handler: @escaping (CVPixelBuffer, Double) -> Void,
               failed: @escaping @Sendable (Error) -> Void) {
        nonisolated(unsafe) let handler = handler
        queue.async { [self] in
            generation += 1
            self.handler = handler
            do {
                try configure()
                if !session.isRunning { session.startRunning() }
                guard session.isRunning else { throw Failure.cannotStart }
            } catch {
                self.handler = nil
                failed(error)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            handler = nil
            generation += 1
            let mine = generation
            // Drop the input too, so the camera light goes off at once.
            queue.async { [self] in
                guard mine == generation else { return }
                if session.isRunning { session.stopRunning() }
                session.beginConfiguration()
                session.inputs.forEach(session.removeInput)
                session.commitConfiguration()
            }
        }
    }

    private func configure() throws {
        guard Self.isAllowed else { throw Failure.notAllowed }
        guard let device = Self.trustedDevice() else { throw Failure.noCamera }
        if let current = session.inputs.first as? AVCaptureDeviceInput, current.device == device { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw Failure.cannotStart }
        session.addInput(input)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        if session.outputs.isEmpty {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else { throw Failure.cannotStart }
            session.addOutput(output)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let handler, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        handler(pixels, CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds)
    }
}
