import Foundation

/// A point in image pixels, origin at the top left.
public struct Vec2: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static func * (a: Vec2, s: Double) -> Vec2 { Vec2(a.x * s, a.y * s) }
    public func dot(_ b: Vec2) -> Double { x * b.x + y * b.y }
    public func cross(_ b: Vec2) -> Double { x * b.y - y * b.x }
    public var length: Double { (x * x + y * y).squareRoot() }

    public static func mean(_ points: [Vec2]) -> Vec2 {
        guard !points.isEmpty else { return Vec2(0, 0) }
        return points.reduce(Vec2(0, 0), +) * (1 / Double(points.count))
    }
}

public struct Box: Equatable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var area: Double { width * height }
    public func contains(_ other: Box) -> Bool {
        other.x >= x && other.y >= y
            && other.x + other.width <= x + width && other.y + other.height <= y + height
    }
}

/// The five points face matching is aligned on. "Left" means left in the image.
public struct FaceLandmarks: Equatable, Sendable {
    public var leftEye, rightEye, nose, leftMouth, rightMouth: Vec2
    /// Height of the eye opening divided by its width, averaged over both eyes.
    public var eyeOpenness: Double

    public init(leftEye: Vec2, rightEye: Vec2, nose: Vec2, leftMouth: Vec2, rightMouth: Vec2,
                eyeOpenness: Double) {
        self.leftEye = leftEye; self.rightEye = rightEye; self.nose = nose
        self.leftMouth = leftMouth; self.rightMouth = rightMouth
        self.eyeOpenness = eyeOpenness
    }

    public var points: [Vec2] { [leftEye, rightEye, nose, leftMouth, rightMouth] }
    public var eyeMiddle: Vec2 { (leftEye + rightEye) * 0.5 }
    public var mouthMiddle: Vec2 { (leftMouth + rightMouth) * 0.5 }
    public var eyeDistance: Double { (rightEye - leftEye).length }
    public var eyeToMouth: Double { (mouthMiddle - eyeMiddle).length }

    /// The nose tip written in axes made of the eye line (`across`) and the eye-to-mouth
    /// line (`down`). Moving, tilting or turning a flat picture leaves both numbers almost
    /// unchanged. Turning a real head changes them, because the nose sticks out.
    public var noseInFaceAxes: (across: Double, down: Double)? {
        let u = rightEye - leftEye, v = mouthMiddle - eyeMiddle, n = nose - eyeMiddle
        let det = u.cross(v)
        guard abs(det) > 1e-6 else { return nil }
        return (n.cross(v) / det, u.cross(n) / det)
    }

    /// Face box in the proportions the liveness models were trained on. The ratios are
    /// medians measured on about 500 photos against the YuNet detector's box.
    public var modelBox: Box {
        let d = eyeToMouth, c = (eyeMiddle + mouthMiddle) * 0.5
        let w = 2.154 * d, h = 2.824 * d
        return Box(x: c.x - w / 2, y: c.y - 0.134 * d - h / 2, width: w, height: h)
    }
}

/// Rotation, uniform scale and shift that best maps one point set onto another.
public struct SimilarityTransform: Equatable, Sendable {
    public var a, b, tx, ty: Double // x' = a x - b y + tx ; y' = b x + a y + ty

    public init?(from source: [Vec2], to target: [Vec2]) {
        guard source.count == target.count, source.count >= 2 else { return nil }
        let ms = Vec2.mean(source), mt = Vec2.mean(target)
        var dot = 0.0, cross = 0.0, norm = 0.0
        for (s, t) in zip(source, target) {
            let p = s - ms, q = t - mt
            dot += p.dot(q); cross += p.cross(q); norm += p.dot(p)
        }
        guard norm > 1e-9, dot * dot + cross * cross > 1e-18 else { return nil }
        a = dot / norm; b = cross / norm
        tx = mt.x - (a * ms.x - b * ms.y)
        ty = mt.y - (b * ms.x + a * ms.y)
    }

    public func apply(_ p: Vec2) -> Vec2 { Vec2(a * p.x - b * p.y + tx, b * p.x + a * p.y + ty) }

    public func applyInverse(_ p: Vec2) -> Vec2 {
        let s = a * a + b * b, x = p.x - tx, y = p.y - ty
        return Vec2((a * x + b * y) / s, (-b * x + a * y) / s)
    }
}
