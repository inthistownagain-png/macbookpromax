import AppKit
import DockCore

enum AppInfo {
    /// Placeholder. Change it here and in scripts/bundle.sh.
    static let name = "Berth"
    static let version = "0.1"
    static var supportFolder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

/// Runs on the main actor, soon.
func onMain(_ work: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
}

enum Shell {
    struct Result { var status: Int32; var output: String; var ok: Bool { status == 0 } }

    /// Runs a tool off the main thread and never through a shell, so arguments can't be misread as commands.
    static func run(_ tool: String, _ args: [String], timeout: Double = 15, done: @escaping @MainActor (Result) -> Void = { _ in }) {
        DispatchQueue.global(qos: .utility).async {
            let r = wait(tool, args, timeout: timeout)
            onMain { done(r) }
        }
    }

    static func wait(_ tool: String, _ args: [String], timeout: Double = 15) -> Result {
        guard let path = locate(tool) else { return Result(status: 127, output: "") }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return Result(status: 126, output: "") }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return Result(status: p.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    /// Apps opened from Finder don't get the Terminal's PATH, so look where tools are usually installed.
    static func locate(_ tool: String) -> String? {
        if tool.hasPrefix("/") { return tool }
        let folders = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
        return folders.map { $0 + "/" + tool }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
