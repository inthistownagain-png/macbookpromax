import AppKit
import IslandCore

/// The working name. Change it here, in Resources/Info.plist, scripts/build-app.sh and Package.swift.
let appName = "Islet"

/// A repeating timer that also fires while menus are open.
@MainActor @discardableResult
func every(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Timer {
    let timer = Timer(timeInterval: seconds, repeats: true) { _ in MainActor.assumeIsolated { work() } }
    timer.tolerance = seconds * 0.1
    RunLoop.main.add(timer, forMode: .common)
    return timer
}

struct ToolResult: Sendable {
    var output: Data
    var errors: String
    var status: Int32
}

/// Runs a command line tool off the main thread.
func runTool(_ path: String, _ arguments: [String]) async -> ToolResult {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let out = Pipe(), err = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = out
            process.standardError = err
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch {
                continuation.resume(returning: ToolResult(output: Data(), errors: error.localizedDescription, status: -1))
                return
            }
            // These tools write little to stderr, so reading the pipes in turn cannot fill one up.
            let output = out.fileHandleForReading.readDataToEndOfFile()
            let errors = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            continuation.resume(returning: ToolResult(output: output, errors: String(decoding: errors, as: UTF8.self),
                                                      status: process.terminationStatus))
        }
    }
}

@MainActor
func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

@MainActor
func openPrivacySettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
        NSWorkspace.shared.open(url)
    }
}
