import AppKit
import ApplicationServices

/// Reads unread counts from the hidden macOS Dock, which still keeps them. Needs the Accessibility permission.
enum Badges {
    static var allowed: Bool { AXIsProcessTrusted() }
    static func ask() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Badge text by app name. Call off the main thread, since the Dock can be slow to answer.
    static func read() -> [String: String] {
        guard allowed, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 1)
        var out: [String: String] = [:]
        for list in children(root) {
            for item in children(list) {
                if let badge = value(item, "AXStatusLabel") as? String, !badge.isEmpty, let title = value(item, kAXTitleAttribute) as? String { out[title] = badge }
            }
        }
        return out
    }
    private static func value(_ e: AXUIElement, _ key: String) -> AnyObject? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil
    }
    private static func children(_ e: AXUIElement) -> [AXUIElement] { value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
}
