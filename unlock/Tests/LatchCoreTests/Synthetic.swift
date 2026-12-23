import Foundation
@testable import LatchCore

/// A tiny pinhole-camera head, to compare a real turning head with a turned flat photo.
enum Synthetic {
    // Millimetres: x right, y down, z towards the camera.
    static let head: [(Double, Double, Double)] = [
        (-32, 0, 0), (32, 0, 0), (0, 36, 28), (-24, 66, 4), (24, 66, 4),
    ]

    static func landmarks(yaw: Double = 0, pitch: Double = 0, roll: Double = 0, flat: Bool = false,
                          open: Double = 0.3, shift: Vec2 = Vec2(0, 0), noise: Double = 0,
                          distance: Double = 550, using rng: inout some RandomNumberGenerator) -> FaceLandmarks {
        let p = head.map { point -> Vec2 in
            var (x, y, z) = point
            if flat { z = 0 }
            (x, z) = (x * cos(yaw) + z * sin(yaw), -x * sin(yaw) + z * cos(yaw))
            (y, z) = (y * cos(pitch) - z * sin(pitch), y * sin(pitch) + z * cos(pitch))
            (x, y) = (x * cos(roll) - y * sin(roll), x * sin(roll) + y * cos(roll))
            let f = 1000 / (distance - z)
            return Vec2(640 + x * f + shift.x + Double.random(in: -1...1, using: &rng) * noise,
                        360 + y * f + shift.y + Double.random(in: -1...1, using: &rng) * noise)
        }
        return FaceLandmarks(leftEye: p[0], rightEye: p[1], nose: p[2], leftMouth: p[3], rightMouth: p[4],
                             eyeOpenness: open)
    }
}

/// Repeatable random numbers.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
