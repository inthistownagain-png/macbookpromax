import CoreImage
import CoreML
import CoreVideo
import Foundation
import LatchCore
import Vision

/// Turns a frame into landmarks, an embedding and a liveness score. Everything runs on the Mac.
/// Use one instance from one queue at a time.
final class FaceAnalyzer: @unchecked Sendable {
    enum Failure: LocalizedError {
        case modelMissing(String), badOutput
        var errorDescription: String? {
            switch self {
            case .modelMissing(let name): "The model \(name) is missing from the app."
            case .badOutput: "A model returned something unexpected."
            }
        }
    }

    struct Result: Sendable {
        var landmarks: FaceLandmarks
        var embedding: [Float]
        var realness: Double?
        var insideDeviceShape: Bool
    }

    private let embedder, livenessNear, livenessWide: MLModel
    private var frame = 0
    private var lastShape = false

    /// Folder with the three `.mlpackage` files. In the app this is Resources/Models.
    init(models folder: URL) throws {
        func load(_ name: String) throws -> MLModel {
            let package = folder.appendingPathComponent("\(name).mlpackage")
            guard FileManager.default.fileExists(atPath: package.path) else { throw Failure.modelMissing(name) }
            // Compiling here means the build needs no Xcode. The result goes to a private
            // temporary folder and is removed once loaded.
            let compiled = try MLModel.compileModel(at: package)
            defer { try? FileManager.default.removeItem(at: compiled) }
            return try MLModel(contentsOf: compiled)
        }
        embedder = try load("FaceEmbedding")
        livenessNear = try load("LivenessNear")
        livenessWide = try load("LivenessWide")
    }

    /// Looks at the largest face. Returns nil when there is none.
    func analyze(_ pixels: CVPixelBuffer) throws -> Result? {
        guard let image = Self.copy(pixels) else { return nil }
        return try analyze(image, handler: VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up))
    }

    func analyze(_ image: PixelImage, handler: VNImageRequestHandler) throws -> Result? {
        frame += 1
        let faces = VNDetectFaceLandmarksRequest()
        try handler.perform([faces])
        let size = CGSize(width: image.width, height: image.height)
        guard let face = faces.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }),
              let landmarks = Self.landmarks(face, size: size) else { return nil }

        if frame % 4 == 1 { lastShape = try Self.isInsideDeviceShape(landmarks.modelBox, handler, size) }

        guard let aligned = image.alignedFace(landmarks) else { return nil }
        let embedding = try run(embedder, aligned, side: PixelImage.embeddingSide, output: "embedding")

        // The liveness models look at the face with a little and with a lot of background.
        var realness: Double?
        if let near = image.livenessPatch(landmarks.modelBox, scale: 2.7),
           let wide = image.livenessPatch(landmarks.modelBox, scale: 4.0) {
            let a = try run(livenessNear, near, side: PixelImage.livenessSide, output: "probabilities")
            let b = try run(livenessWide, wide, side: PixelImage.livenessSide, output: "probabilities")
            guard a.count == 3, b.count == 3 else { throw Failure.badOutput }
            realness = Double(a[1] + b[1]) / 2 // class 1 is "real"
        }
        return Result(landmarks: landmarks, embedding: embedding, realness: realness, insideDeviceShape: lastShape)
    }

    func embedding(ofAligned values: [Float]) throws -> [Float] {
        try run(embedder, values, side: PixelImage.embeddingSide, output: "embedding")
    }
    func liveness(near: [Float], wide: [Float]) throws -> (near: [Float], wide: [Float]) {
        (try run(livenessNear, near, side: PixelImage.livenessSide, output: "probabilities"),
         try run(livenessWide, wide, side: PixelImage.livenessSide, output: "probabilities"))
    }

    private func run(_ model: MLModel, _ values: [Float], side: Int, output: String) throws -> [Float] {
        let input = try MLMultiArray(shape: [1, 3, NSNumber(value: side), NSNumber(value: side)], dataType: .float32)
        guard input.count == values.count else { throw Failure.badOutput }
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { target, _ in
            _ = target.update(fromContentsOf: values)
        }
        let result = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": input]))
        guard let array = result.featureValue(for: output)?.multiArrayValue else { throw Failure.badOutput }
        return (0..<array.count).map { array[$0].floatValue }
    }

    // MARK: Vision

    static func landmarks(_ face: VNFaceObservation, size: CGSize) -> FaceLandmarks? {
        guard let marks = face.landmarks, let eyeA = marks.leftEye, let eyeB = marks.rightEye,
              let noseRegion = marks.noseCrest ?? marks.nose, let lips = marks.outerLips else { return nil }
        // Vision counts from the bottom left; the rest of the app counts from the top left.
        func points(_ r: VNFaceLandmarkRegion2D) -> [Vec2] {
            r.pointsInImage(imageSize: size).map { Vec2($0.x, size.height - $0.y) }
        }
        let a = points(eyeA), b = points(eyeB), nosePoints = points(noseRegion), mouth = points(lips)
        guard a.count >= 4, b.count >= 4, !nosePoints.isEmpty, mouth.count >= 4 else { return nil }
        let eyes = [a, b].sorted { Vec2.mean($0).x < Vec2.mean($1).x }
        let left = Vec2.mean(eyes[0]), right = Vec2.mean(eyes[1])
        let across = right - left
        guard across.length > 1 else { return nil }
        let axis = across * (1 / across.length)
        // The nose tip is the lowest point of the crest, measured away from the eye line.
        let middle = (left + right) * 0.5
        let nose = nosePoints.max { axis.cross($0 - middle) < axis.cross($1 - middle) }!
        let leftMouth = mouth.min { $0.dot(axis) < $1.dot(axis) }!
        let rightMouth = mouth.max { $0.dot(axis) < $1.dot(axis) }!

        func openness(_ eye: [Vec2]) -> Double {
            let along = eye.map { $0.dot(axis) }, up = eye.map { axis.cross($0) }
            let width = along.max()! - along.min()!
            return width > 0 ? (up.max()! - up.min()!) / width : 0
        }
        return FaceLandmarks(leftEye: left, rightEye: right, nose: nose, leftMouth: leftMouth,
                             rightMouth: rightMouth, eyeOpenness: (openness(a) + openness(b)) / 2)
    }

    /// A clean four-sided outline tightly around the face suggests a phone, tablet or print.
    private static func isInsideDeviceShape(_ face: Box, _ handler: VNImageRequestHandler, _ size: CGSize) throws -> Bool {
        let request = VNDetectRectanglesRequest()
        request.minimumConfidence = 0.8
        request.minimumAspectRatio = 0.4
        request.maximumAspectRatio = 1
        request.minimumSize = 0.2
        request.maximumObservations = 8
        try handler.perform([request])
        return (request.results ?? []).contains { r in
            let b = r.boundingBox
            let box = Box(x: b.minX * size.width, y: (1 - b.maxY) * size.height,
                          width: b.width * size.width, height: b.height * size.height)
            return box.contains(face) && box.area < 9 * face.area
        }
    }

    /// A quick check for someone close enough to scan. Much lighter than `analyze`.
    static func seesFace(_ pixels: CVPixelBuffer) -> Bool {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up).perform([request])
        return (request.results ?? []).contains { $0.boundingBox.width >= 0.07 }
    }

    static func copy(_ pixels: CVPixelBuffer) -> PixelImage? {
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(pixels), height = CVPixelBufferGetHeight(pixels)
        let bytes = [UInt8](UnsafeRawBufferPointer(start: base, count: row * height))
        return PixelImage(width: CVPixelBufferGetWidth(pixels), height: height, bytesPerRow: row, bytes: bytes)
    }
}
