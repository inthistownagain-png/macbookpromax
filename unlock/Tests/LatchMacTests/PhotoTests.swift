import ImageIO
import LatchCore
import Vision
import XCTest
@testable import LatchMac

/// Checks the whole picture path with real photos. The photos aren't in the repository:
/// scripts/fetch-test-photos.py downloads them, and without them these tests are skipped.
final class PhotoTests: XCTestCase {
    private func folder(_ name: String) throws -> URL {
        guard let root = ProcessInfo.processInfo.environment["FACELATCH_PHOTOS"] else {
            throw XCTSkip("FACELATCH_PHOTOS is not set")
        }
        return URL(fileURLWithPath: root).appendingPathComponent(name)
    }

    private func load(_ url: URL) throws -> (PixelImage, CGImage) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        try bytes.withUnsafeMutableBytes { raw in
            let c = try XCTUnwrap(CGContext(data: raw.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                            bytesPerRow: cg.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info))
            c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        }
        return (try XCTUnwrap(PixelImage(width: cg.width, height: cg.height, bytesPerRow: cg.width * 4, bytes: bytes)), cg)
    }

    func testLivenessTellsARealFaceFromScreenAndPrint() throws {
        let dir = try folder("liveness"), analyzer = try FaceAnalyzer(models: modelFolder)
        func score(_ name: String) throws -> Double {
            let (image, cg) = try load(dir.appendingPathComponent(name))
            let r = try XCTUnwrap(analyzer.analyze(image, handler: VNImageRequestHandler(cgImage: cg)), "no face in \(name)")
            print("RESULT liveness \(name) \(r.realness ?? -1) deviceShape \(r.insideDeviceShape)")
            return try XCTUnwrap(r.realness)
        }
        XCTAssertGreaterThan(try score("image_T1.jpg"), Strictness.strict.minimumRealness)
        XCTAssertLessThan(try score("image_F1.jpg"), Strictness.relaxed.minimumRealness)
        XCTAssertLessThan(try score("image_F2.jpg"), Strictness.relaxed.minimumRealness)
    }

    /// Files are named Person_Name_0001.jpg. Five photos enrol each person, the rest are tries.
    func testMatchingWithVisionLandmarks() throws {
        let dir = try folder("people"), analyzer = try FaceAnalyzer(models: modelFolder)
        var people: [String: [[Float]]] = [:]
        var missed = 0
        for url in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path })
        where url.pathExtension == "jpg" {
            let (image, cg) = try load(url)
            guard let r = try analyzer.analyze(image, handler: VNImageRequestHandler(cgImage: cg)) else { missed += 1; continue }
            people[String(url.deletingPathExtension().lastPathComponent.dropLast(5)), default: []].append(r.embedding)
        }
        let enrolled = people.filter { $0.value.count > 5 }.map { SavedFace(name: $0.key, samples: Array($0.value.prefix(5))) }
        var own: [Float] = [], others: [Float] = []
        for face in enrolled {
            for (name, photos) in people {
                for e in name == face.name ? Array(photos.dropFirst(5)) : photos {
                    let s = FaceMatcher.score(e, against: face)
                    if name == face.name { own.append(s) } else { others.append(s) }
                }
            }
        }
        XCTAssertGreaterThan(own.count, 50)
        for s in Strictness.allCases {
            let refused = Double(own.filter { $0 < s.minimumSimilarity }.count) / Double(own.count)
            let wrong = Double(others.filter { $0 >= s.minimumSimilarity }.count) / Double(others.count)
            print("RESULT matching \(s.rawValue) ownRefused \(refused) of \(own.count) strangersAccepted \(wrong) of \(others.count) missedFaces \(missed)")
            XCTAssertLessThan(wrong, 0.001)
            XCTAssertLessThan(refused, 0.15)
        }
    }
}
