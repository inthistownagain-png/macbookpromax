import AppKit
import Combine
import PadCore

/// Settings and live status, shared by the controller and the windows.
@MainActor
final class AppModel: ObservableObject {
    struct Teaching {
        var layoutID: UUID
        var session: TeachingSession
        var message: String
        var isFinished = false
    }

    @Published var library: PadLibrary { didSet { if library != oldValue { scheduleSave() } } }
    @Published var isPaused = false
    @Published var isTrusted = AXIsProcessTrusted()
    @Published var trackpadCount = 0
    @Published var saveError: String?
    @Published var teaching: Teaching?

    private let store: LibraryStore
    private var pendingSave: DispatchWorkItem?

    static var defaultStore: LibraryStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LibraryStore(url: support.appendingPathComponent("Padwork/library.json"))
    }

    init(store: LibraryStore) {
        self.store = store
        library = store.load()
    }

    var statusText: String {
        if !isTrusted { return "Needs permission to control this Mac" }
        if trackpadCount == 0 { return "No trackpad found" }
        if isPaused { return "Paused" }
        return "Hold \(library.holdKey.title) to use the pad"
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try store.save(library)
            saveError = nil
        } catch {
            saveError = "Your changes couldn’t be saved: \(error.localizedDescription)"
        }
    }

    // MARK: - Teaching

    func startTeaching(layoutID: UUID) {
        let gestures = library.layouts.first { $0.id == layoutID }?.gestures ?? []
        teaching = Teaching(layoutID: layoutID, session: TeachingSession(existing: gestures),
                            message: "Hold \(library.holdKey.title) and draw your shape on the trackpad.")
    }

    func teach(_ stroke: [PadPoint]) {
        guard var current = teaching, !current.isFinished else { return }
        switch current.session.add(stroke) {
        case .accepted(let remaining):
            current.message = remaining == 1 ? "Good. Draw it once more." : "Good. Draw it \(remaining) more times."
        case .inconsistent:
            current.message = "That one looked different from the others. Draw the same shape again."
        case .tooSimilar(let name):
            current.message = "That is too close to “\(name)”. Try a shape that is easier to tell apart."
        case .finished:
            current.message = "Got it. Choose a name and what it should do."
            current.isFinished = true
        }
        teaching = current
    }

    func finishTeaching(name: String, action: PadAction) {
        guard let current = teaching, current.isFinished,
              let index = library.layouts.firstIndex(where: { $0.id == current.layoutID }) else { return }
        library.layouts[index].gestures.append(
            ShapeGesture(name: name, samples: current.session.samples, action: action))
        teaching = nil
    }
}
