import AppKit

let arguments = CommandLine.arguments
if arguments.count == 3, arguments[1] == "--watch", let pid = pid_t(arguments[2]) { SystemDock.watch(pid) }
if arguments.contains("--restore") { SystemDock.restore(); exit(0) }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
