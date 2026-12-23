import AppKit
import SwiftUI
import XCTest
@testable import LatchMac

final class ScreenshotTests: XCTestCase {
    /// Lays out the settings window, and saves a picture of it when FACELATCH_SNAPSHOTS is set.
    @MainActor
    func testSettingsWindowRenders() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "facelatch.tests"))
        defaults.removePersistentDomain(forName: "facelatch.tests")
        let model = AppModel(models: modelFolder, store: VaultStore(service: "app.facelatch.tests.none"), defaults: defaults)
        XCTAssertEqual(model.statusText, "Setup isn't finished")
        XCTAssertFalse(model.isReady)
        XCTAssertTrue(model.canStartScan, "a new install must look on wake and on Space")
        model.scanOnWake = false
        model.scanOnSpace = false
        XCTAssertTrue(model.canStartScan)
        model.watchWhileLocked = false
        XCTAssertFalse(model.canStartScan)
        model.scanOnSpace = true

        let host = NSHostingView(rootView: SettingsView(model: model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        if let folder = ProcessInfo.processInfo.environment["FACELATCH_SNAPSHOTS"] {
            try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("settings.png"))
        }
    }
}
