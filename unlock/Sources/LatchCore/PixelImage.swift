import Foundation

/// A tightly packed or padded BGRA frame, plus the two crops the models need.
public struct PixelImage: Sendable {
    public let width, height, bytesPerRow: Int
    public let bytes: [UInt8]

    public init?(width: Int, height: Int, bytesPerRow: Int, bytes: [UInt8]) {
        guard width > 1, height > 1, bytesPerRow >= width * 4, bytes.count >= bytesPerRow * height
        else { return nil }
        self.width = width; self.height = height; self.bytesPerRow = bytesPerRow; self.bytes = bytes
    }

    public enum ChannelOrder { case rgb, bgr }

    public static let embeddingSide = 112
    public static let livenessSide = 80

    /// Where the five landmarks sit in an aligned 112 x 112 face (the usual ArcFace layout).
    static let alignedPoints = [
        Vec2(38.2946, 51.6963), Vec2(73.5318, 51.5014), Vec2(56.0252, 71.7366),
        Vec2(41.5493, 92.3655), Vec2(70.7299, 92.2041),
    ]

    /// Straightened face for the embedding model: RGB planes, values 0...255.
    public func alignedFace(_ landmarks: FaceLandmarks) -> [Float]? {
        guard let t = SimilarityTransform(from: landmarks.points, to: Self.alignedPoints) else { return nil }
        return sample(side: Self.embeddingSide, order: .rgb) { x, y in
            t.applyInverse(Vec2(Double(x), Double(y)))
        }
    }

    /// Face with some background for a liveness model: BGR planes, values 0...255.
    /// `scale` is how many face boxes wide the crop is. It shrinks to fit the frame.
    public func livenessPatch(_ box: Box, scale wanted: Double) -> [Float]? {
        guard box.width > 1, box.height > 1 else { return nil }
        let scale = min(Double(height - 1) / box.height, Double(width - 1) / box.width, wanted)
        let w = box.width * scale, h = box.height * scale
        let left = min(max(box.x + box.width / 2 - w / 2, 0), Double(width - 1) - w)
        let top = min(max(box.y + box.height / 2 - h / 2, 0), Double(height - 1) - h)
        let side = Double(Self.livenessSide)
        return sample(side: Self.livenessSide, order: .bgr) { x, y in
            Vec2(left + (Double(x) + 0.5) * w / side - 0.5, top + (Double(y) + 0.5) * h / side - 0.5)
        }
    }

    /// Bilinear sampling. Points outside the frame read as black.
    private func sample(side: Int, order: ChannelOrder, _ map: (Int, Int) -> Vec2) -> [Float] {
        var out = [Float](repeating: 0, count: 3 * side * side)
        let plane = side * side
        bytes.withUnsafeBufferPointer { src in
            for y in 0..<side {
                for x in 0..<side {
                    let p = map(x, y)
                    let fx = p.x.rounded(.down), fy = p.y.rounded(.down)
                    guard fx >= -1, fy >= -1, fx < Double(width), fy < Double(height) else { continue }
                    let x0 = Int(fx), y0 = Int(fy)
                    let dx = Float(p.x - fx), dy = Float(p.y - fy)
                    for channel in 0..<3 {
                        func at(_ px: Int, _ py: Int) -> Float {
                            guard px >= 0, py >= 0, px < width, py < height else { return 0 }
                            return Float(src[py * bytesPerRow + px * 4 + channel])
                        }
                        let top = at(x0, y0) * (1 - dx) + at(x0 + 1, y0) * dx
                        let bottom = at(x0, y0 + 1) * (1 - dx) + at(x0 + 1, y0 + 1) * dx
                        let target = order == .bgr ? channel : 2 - channel
                        out[target * plane + y * side + x] = top * (1 - dy) + bottom * dy
                    }
                }
            }
        }
        return out
    }
}
