import AppKit
import Combine
import SwiftTerm

/// One shell that keeps running while the island is closed. Quitting the app hangs it up.
@MainActor
final class TerminalService: ObservableObject, @preconcurrency LocalProcessTerminalViewDelegate {
    @Published private(set) var isRunning = false
    private(set) lazy var view: LocalProcessTerminalView = {
        let view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.nativeBackgroundColor = .black
        view.nativeForegroundColor = .white
        view.processDelegate = self
        return view
    }()

    func start() {
        guard !isRunning else { return }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        // A leading dash asks for a login shell, as Terminal does.
        view.startProcess(executable: shell, execName: "-" + (shell as NSString).lastPathComponent)
        isRunning = true
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) { isRunning = false }
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}
