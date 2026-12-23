import AppKit
import PadCore

/// Connects the hold key, the trackpad, the overlay and the actions.
@MainActor
final class PadController {
    private let model: AppModel
    private let overlay = OverlayController()
    private let keys = KeyWatcher()
    private let pointer = PointerLock()
    private let actions = ActionRunner()
    private var machine = HoldKeyMachine()
    private var engine = GestureEngine()
    private var layout = PadLayout(name: "")
    private var steps: [PadEdge: StepAccumulator] = [:]
    private var holdTimer: Timer?
    private var watchdog: Timer?
    private var healthTimer: Timer?
    private var wakeObserver: NSObjectProtocol?

    init(model: AppModel) { self.model = model }

    func start() {
        TouchSource.shared.onFrame = { [weak self] in self?.receive($0) }
        keys.onInput = { [weak self] in self?.receive($0) }
        connectTrackpads()
        checkHealth()
        healthTimer = repeating(2) { [weak self] in self?.checkHealth() }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.connectTrackpads() }
            }
    }

    func stop() {
        close()
        healthTimer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        keys.stop()
        TouchSource.shared.stop()
    }

    private func repeating(_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func connectTrackpads() {
        close()
        _ = engine.reset()
        let count = TouchSource.shared.start()
        if model.trackpadCount != count { model.trackpadCount = count }
    }

    /// Permission can be granted or withdrawn at any time, and trackpads come and go.
    private func checkHealth() {
        let trusted = AXIsProcessTrusted()
        if model.isTrusted != trusted { model.isTrusted = trusted }
        if trusted {
            if !keys.isRunning { _ = keys.start() }
        } else {
            close()
            keys.stop()
        }
        if keys.holdKey != model.library.holdKey {
            close()
            keys.holdKey = model.library.holdKey
        }
        if TouchSource.shared.devicesChanged { connectTrackpads() }
    }

    // MARK: - Opening and closing the pad

    private func receive(_ input: KeyWatcher.Input) {
        guard !model.isPaused else {
            close()
            return
        }
        let output: HoldKeyMachine.Output?
        switch input {
        case .holdDown: output = machine.keyDown()
        case .holdUp: output = machine.keyUp()
        case .other: output = machine.interrupted()
        }
        apply(output)
    }

    private func apply(_ output: HoldKeyMachine.Output?) {
        holdTimer?.invalidate()
        holdTimer = nil
        switch output {
        case .startTimer:
            let timer = Timer(timeInterval: model.library.holdDelay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.apply(self.machine.timerFired())
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            holdTimer = timer
        case .activate: open()
        case .deactivate: finish()
        case nil: break
        }
    }

    private func open() {
        // Taking over in the middle of a drag would leave the other app holding the item.
        guard NSEvent.pressedMouseButtons == 0, pointer.engage() else {
            _ = machine.interrupted()
            return
        }
        let teaching = model.teaching != nil
        layout = model.library.layout(forApp: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        actions.refreshKeyboard()
        steps = [:]
        let edges = teaching ? [] : Set(PadEdge.allCases.filter { layout[$0] != nil })
        engine.begin(edges: edges, buttonCount: teaching ? 0 : layout.buttons.count)
        overlay.open(layout: teaching ? PadLayout(name: "Draw your shape") : layout,
                     zones: engine.zones, visible: model.library.showOverlay || teaching)

        // If the release is ever missed, this gives the pointer back.
        let flag = genericFlag(model.library.holdKey)
        watchdog = repeating(0.25) { [weak self] in
            if !CGEventSource.flagsState(.hidSystemState).contains(flag) { self?.close() }
        }
    }

    private func finish() {
        watchdog?.invalidate()
        watchdog = nil
        _ = engine.end()
        pointer.release()
        overlay.close()
    }

    /// Closes the pad whatever state it is in.
    private func close() {
        apply(machine.keyUp())
    }

    private func genericFlag(_ key: HoldKey) -> CGEventFlags {
        switch key {
        case .rightCommand: return .maskCommand
        case .rightOption: return .maskAlternate
        case .rightControl: return .maskControl
        case .rightShift: return .maskShift
        case .function: return .maskSecondaryFn
        }
    }

    // MARK: - Gestures

    private func receive(_ frame: TouchFrame) {
        let events = engine.process(frame)
        guard engine.isActive else { return }
        overlay.state.fingers = frame.touches.map(\.position)
        overlay.state.aspect = frame.aspect
        events.forEach(handle)
    }

    private func handle(_ event: GestureEngine.Event) {
        let state = overlay.state
        switch event {
        case .sliderBegan(let edge):
            guard let slider = layout[edge] else { return }
            steps[edge] = slider.target.stepSize.map { StepAccumulator(stepSize: $0) }
            state.activeEdge = edge
            state.show(slider.target.title)
        case .sliderMoved(let edge, let travel):
            guard let slider = layout[edge] else { return }
            slide(slider, edge, travel * slider.sensitivity * (slider.inverted ? -1 : 1))
        case .sliderEnded(let edge):
            steps[edge] = nil
            if state.activeEdge == edge { state.activeEdge = nil }
        case .buttonHighlighted(let index):
            state.highlightedButton = index
        case .buttonFired(let index):
            guard layout.buttons.indices.contains(index) else { return }
            perform(layout.buttons[index].action, named: layout.buttons[index].label)
        case .strokeUpdated(let points):
            state.stroke = points
        case .strokeCancelled:
            state.stroke = []
        case .strokeEnded(let points):
            state.stroke = []
            if model.teaching != nil {
                model.teach(points)
                state.show(model.teaching?.message ?? "")
            } else if let match = ShapeRecognizer.recognize(points, in: layout.gestures),
                      let gesture = layout.gestures.first(where: { $0.id == match.gestureID }) {
                perform(gesture.action, named: gesture.name)
            } else {
                state.show(layout.gestures.isEmpty ? "No shapes taught yet" : "No clear match")
            }
        }
    }

    private func perform(_ action: PadAction, named name: String) {
        let problem = actions.run(action)
        overlay.state.show(problem ?? name)
        if problem == nil { tick() }
    }

    private func slide(_ slider: SliderBinding, _ edge: PadEdge, _ travel: Double) {
        let state = overlay.state
        switch slider.target {
        case .volume:
            let value = OutputVolume.change(by: travel)
            state.show(value == nil ? "This output has no volume control" : "Volume", value: value)
        case .brightness:
            let value = DisplayBrightness.change(by: travel)
            state.show(value == nil ? "This display can’t be dimmed from here" : "Brightness", value: value)
        case .zoom, .undoRedo, .trackPosition, .keys:
            guard let count = steps[edge]?.add(travel), count != 0 else { return }
            tick()
            if slider.target == .trackPosition {
                actions.seek(by: count * 5) { [weak state] in if let problem = $0 { state?.show(problem) } }
                return
            }
            let stroke = keyStroke(slider.target, forward: count > 0)
            for _ in 0..<min(abs(count), 10) { actions.press(stroke) }
        }
    }

    private func keyStroke(_ target: SliderTarget, forward: Bool) -> KeyStroke {
        switch target {
        case .keys(let decrease, let increase): return forward ? increase : decrease
        case .undoRedo: return KeyStroke(key: "z", modifiers: forward ? [.command, .shift] : .command)
        default: return KeyStroke(key: forward ? "=" : "-", modifiers: .command)
        }
    }

    private func tick() {
        guard model.library.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}
