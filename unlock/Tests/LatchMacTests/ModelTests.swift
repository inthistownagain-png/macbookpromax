import LatchCore
import XCTest
@testable import LatchMac

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let modelFolder = packageRoot.appendingPathComponent("Models")

/// The converted models must give the same numbers as the originals did in PyTorch.
final class ModelTests: XCTestCase {
    private func pattern(_ n: Int) -> [Float] { (0..<n).map { Float(($0 * 37 + $0 / 101 * 13) % 256) } }

    func testModelsMatchTheOriginals() throws {
        let file = packageRoot.appendingPathComponent("Tests/LatchMacTests/Golden/golden.json")
        let golden = try JSONDecoder().decode([String: [Float]].self, from: Data(contentsOf: file))
        let analyzer = try FaceAnalyzer(models: modelFolder)
        let embedding = try XCTUnwrap(FaceMatcher.normalized(analyzer.embedding(ofAligned: pattern(3 * 112 * 112))))
        let expected = try XCTUnwrap(FaceMatcher.normalized(XCTUnwrap(golden["FaceEmbedding"])))
        XCTAssertEqual(embedding.count, 128)
        XCTAssertGreaterThan(FaceMatcher.similarity(embedding, expected), 0.999)

        let live = try analyzer.liveness(near: pattern(3 * 80 * 80), wide: pattern(3 * 80 * 80))
        for (got, want) in [(live.near, golden["LivenessNear"]!), (live.wide, golden["LivenessWide"]!)] {
            XCTAssertEqual(got.count, 3)
            for (g, w) in zip(got, want) { XCTAssertEqual(g, w, accuracy: 0.02) }
        }
    }

    func testMissingModelIsReported() {
        XCTAssertThrowsError(try FaceAnalyzer(models: URL(fileURLWithPath: "/nowhere")))
    }
}

final class SafetyTests: XCTestCase {
    func testNothingIsTypedWhenTheMacIsNotLocked() {
        XCTAssertFalse(PasswordTyper.send(SecretBytes("must never appear"), clearing: 0, isLocked: { false }))
    }
    func testThisSessionReadsAsUnlocked() { XCTAssertFalse(SystemLock.isLocked) }
    func testSecretBytes() {
        XCTAssertEqual(SecretBytes("pä$$ 🔑").string, "pä$$ 🔑")
        XCTAssertEqual(SecretBytes("").string, "")
    }
    func testWrongPasswordIsRefused() { XCTAssertFalse(Account.accepts(password: "")) }
}
