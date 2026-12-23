import AppKit
import PadCore
import SwiftUI
import XCTest
@testable import Padwork

@MainActor
final class PadworkTests: XCTestCase {
    private func model() -> AppModel {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return AppModel(store: LibraryStore(url: folder.appendingPathComponent("library.json")))
    }

    /// Lays the view out for real and saves a picture when PADWORK_SNAPSHOTS names a folder.
    private func draw(_ name: String, _ view: some View, _ width: CGFloat, _ height: CGFloat) throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        if let folder = ProcessInfo.processInfo.environment["PADWORK_SNAPSHOTS"] {
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }

    func testWindowsDraw() throws {
        let model = model()
        try draw("settings", SettingsView(model: model), 820, 640)
        let state = OverlayState()
        state.reset(Templates.everyday.makeLayout(), zones: GestureEngine.Zones())
        state.fingers = [PadPoint(0.94, 0.45)]
        state.activeEdge = .right
        state.show("Volume", value: 0.62)
        try draw("overlay", OverlayView(state: state), 520, 360)
        model.startTeaching(layoutID: model.library.defaultLayoutID)
        model.teach([PadPoint(0, 1), PadPoint(0.5, 0), PadPoint(1, 1)])
        try draw("teaching", TeachingSheet(model: model), 460, 300)
    }

    func testTeachingAddsAShape() {
        let model = model()
        model.startTeaching(layoutID: model.library.defaultLayoutID)
        for _ in 0..<3 { model.teach([PadPoint(0, 1), PadPoint(0.5, 0), PadPoint(1, 1)]) }
        XCTAssertEqual(model.teaching?.isFinished, true)
        model.finishTeaching(name: "V", action: .system(.mute))
        XCTAssertNil(model.teaching)
        XCTAssertEqual(model.library.layout(forApp: nil).gestures.map(\.name), ["V"])
    }

    func testKeyboardMapFindsEveryTemplateKey() {
        let map = KeyboardMap.current()
        for name in KeyStroke.usKeyCodes.keys { XCTAssertNotNil(map.key(for: name), name) }
        XCTAssertEqual(map.key(for: "left")?.code, 123)
        XCTAssertEqual(map.name(for: 36), "return")
    }
}
