import AVFoundation
import LatchCore
import SwiftUI

public struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var enrolling = false
    @State private var testing = false
    @State private var askingPassword = false
    @State private var confirmingErase = false
    @State private var askedForTyping = false

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        Form {
            header
            setup
            savedFaces
            unlocking
            recent
            management
            Text("Build \(Bundle.main.object(forInfoDictionaryKey: "FaceLatchCommit") as? String ?? "unknown") on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, idealWidth: 540, minHeight: 560, idealHeight: 720)
        .sheet(isPresented: $enrolling) { EnrolmentView(model: model) }
        .sheet(isPresented: $testing) { TestView(model: model) }
        .sheet(isPresented: $askingPassword) { PasswordView(model: model) }
        .confirmationDialog("Erase the saved password and faces?", isPresented: $confirmingErase) {
            Button("Erase", role: .destructive) { model.eraseEverything() }
        } message: {
            Text("Your Mac password itself doesn't change.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.problem ?? "")
        }
    }

    @ViewBuilder private var header: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: model.isReady ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(model.isReady ? Color.green : Color.secondary)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.statusText).font(.headline)
                    Text("A convenience, not a security upgrade. A good video or a lookalike may get in.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if model.hasVault, !model.isArmed, !model.needsNewPassword {
                    Button("Turn On") { Task { await model.arm() } }.disabled(model.isBusy)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var setup: some View {
        Section("Setup") {
            step("Camera", "Sees your face while the Mac is locked.", done: model.cameraAllowed) {
                Button("Allow") {
                    Task { if await !Camera.askForPermission() { openPrivacy("Privacy_Camera") } }
                }
            }
            step("Typing", "Lets the app type your password at the lock screen. macOS calls it \(PasswordTyper.settingsName).", done: model.typingAllowed) {
                Button("Allow") {
                    askedForTyping = true
                    PasswordTyper.askForPermission()
                    openPrivacy("Privacy_Accessibility")
                }
            }
            if !model.typingAllowed, askedForTyping {
                HStack {
                    Text(typingHelp).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Restart App") { model.restart() }
                }
            }
            step("Mac password", model.needsNewPassword ? "The saved password was refused. Enter the current one."
                 : "Encrypted by the Secure Enclave. Never leaves this Mac.",
                 done: model.hasVault && !model.needsNewPassword) {
                Button("Enter…") { askingPassword = true }
            }
            step("Face", model.isArmed ? "Takes about 20 seconds." : "Save the password first, or turn face unlock on.",
                 done: !model.faces.isEmpty) {
                Button("Add…") { addFace() }.disabled(!model.isArmed || !model.cameraAllowed)
            }
        }
    }

    @ViewBuilder private var savedFaces: some View {
        if model.isArmed, !model.faces.isEmpty {
            Section("Saved faces") {
                ForEach(model.faces) { face in
                    HStack {
                        Text(face.name)
                        Spacer()
                        Button("Remove") { Task { await model.removeFace(face) } }
                    }
                }
                HStack {
                    Button("Add Another Look…") { addFace() }
                        .disabled(model.faces.count >= AppModel.maximumFaces)
                    Button("Test…") { testing = true }
                }
                Text("Anyone whose face you add can unlock this Mac. Each extra face also makes a wrong match a little more likely.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var unlocking: some View {
        Section("Unlocking") {
            Picker("Strictness", selection: $model.strictness) {
                Text("Relaxed").tag(Strictness.relaxed)
                Text("Standard").tag(Strictness.standard)
                Text("Strict").tag(Strictness.strict)
            }
            .pickerStyle(.segmented)
            Text(model.strictness.summary).font(.callout).foregroundStyle(.secondary)
            LabeledContent("Look for") {
                Stepper("\(Int(model.scanSeconds)) seconds", value: $model.scanSeconds, in: 3...10, step: 1)
            }
            Toggle("Whenever the Mac is locked", isOn: $model.watchWhileLocked)
            Toggle("Even if I stay in front after locking", isOn: $model.scanWhenStaying)
                .disabled(!model.watchWhileLocked).padding(.leading, 20)
            Toggle("When the display wakes", isOn: $model.scanOnWake)
            Toggle("When I press Space at the lock screen", isOn: $model.scanOnSpace)
            if model.canStartScan {
                Text(model.watchWhileLocked
                     ? "The camera and its light stay on while the Mac is locked and the display is awake. "
                        + (model.scanWhenStaying
                           ? "If you're still in front of the Mac 5 seconds after locking it, it unlocks again. To keep it locked, move out of view before then."
                           : "After you lock the Mac, step out of view for 2 seconds. It unlocks when you come back.")
                     : "Locking the Mac doesn't start a scan by itself, because you'd still be in front of it.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Turn on at least one of these switches. Otherwise the app never looks for your face.")
                    .font(.callout).foregroundStyle(.red)
            }
            HStack {
                Toggle("Show the animation at the camera", isOn: $model.showsAnimation)
                Button("Preview") { model.overlay.playSuccess() }
            }
            Toggle("Start at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.startsAtLogin = $0 }))
            Toggle("Pause face unlock", isOn: $model.isPaused)
        }
    }

    @ViewBuilder private var recent: some View {
        if !model.log.isEmpty {
            Section("Recent activity") {
                ForEach(model.log.prefix(12)) { entry in
                    LabeledContent(entry.text) { Text(entry.date, style: .time) }
                }
            }
        }
    }

    @ViewBuilder private var management: some View {
        if model.hasVault {
            Section {
                HStack {
                    Button("Change Password…") { askingPassword = true }
                    Spacer()
                    Button("Erase Everything…", role: .destructive) { confirmingErase = true }
                }
            }
        }
    }

    private var typingHelp: String {
        let stale = "If FaceLatch is already switched on in that list, remove it with the minus button, add it again with plus, then restart the app."
        guard PasswordTyper.hasSplitPermission else { return stale }
        return "Choose Override System Protections. Choose Apps doesn't cover the lock screen. " + stale
    }

    private func addFace() {
        Task { if await model.confirmFaceChange() { enrolling = true } }
    }

    private func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    private func step<Action: View>(_ title: String, _ detail: String, done: Bool,
                                    @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : Color.secondary)
                .accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !done { action() }
        }
    }
}

extension Strictness {
    var summary: String {
        switch self {
        case .relaxed: "Quickest. Doesn't wait for a blink or a head turn, so a photo has a better chance."
        case .standard: "Also needs a blink or a small head turn."
        case .strict: "Needs a closer match, a blink and a small head turn. Expect to be refused more often."
        }
    }
}

struct PasswordView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your Mac password").font(.title3.bold())
            Text("macOS has no way for an app to approve an unlock, so this app types your password for you. It is encrypted with a key in the Secure Enclave. While face unlock is on, it is also held in this app's memory.")
                .fixedSize(horizontal: false, vertical: true)
            SecureField("Password", text: $text).onSubmit(save)
            if let message { Text(message).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(text.isEmpty || model.isBusy)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onDisappear { text = "" }
    }

    private func save() {
        guard !text.isEmpty else { return }
        Task {
            message = await model.setPassword(text)
            if message == nil { dismiss() }
        }
    }
}

struct EnrolmentView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var guide = EnrolmentGuide()
    @State private var samples: [[Float]] = []
    @State private var eyeOpenness = 0.0
    @State private var name = ""
    @State private var faceVisible = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 16) {
            CameraPreview(session: model.scanner.camera.session)
                .frame(width: 400, height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(instruction).font(.title3.bold()).multilineTextAlignment(.center)
            ProgressView(value: guide.progress)
            if guide.current == nil {
                TextField("Name this look, such as With glasses", text: $name)
            }
            if let message { Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Start Again", action: begin)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(guide.current != nil || model.isBusy)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear(perform: begin)
        .onDisappear { model.scanner.stop(); samples = [] }
    }

    private var instruction: String {
        guard let pose = guide.current else { return "Done. Save this face?" }
        guard faceVisible else { return "Move into view" }
        return switch pose {
        case .straight: "Look straight at the camera"
        case .oneSide: "Turn your head slightly to one side"
        case .otherSide: "Now slightly to the other side"
        case .up: "Look straight, then lift your chin a little"
        case .down: "Lower your chin a little"
        }
    }

    private func begin() {
        guide = EnrolmentGuide(); samples = []; message = nil
        model.scanner.watch({ result, time in
            faceVisible = result != nil
            guard let result else { guide.lostFace(); return }
            guard guide.current != nil, guide.add(result.landmarks, time: time) != nil else { return }
            guard let sample = FaceMatcher.normalized(result.embedding) else { return begin() }
            // Everyone in one look must be the same person.
            if let first = samples.first, FaceMatcher.similarity(first, sample) < Strictness.relaxed.minimumSimilarity {
                begin()
                message = "The pictures didn't look like one person. Check the light and try again."
                return
            }
            if samples.isEmpty { eyeOpenness = result.landmarks.eyeOpenness } // looking straight
            samples.append(sample)
            if guide.current == nil { model.scanner.stop() }
        }, failed: { message = $0 })
    }

    private func save() {
        Task {
            message = await model.addFace(name: name.trimmingCharacters(in: .whitespaces), samples: samples, eyeOpenness: eyeOpenness)
            if message == nil { dismiss() }
        }
    }
}

/// Shows live scores without unlocking anything.
struct TestView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var live: Scanner.Live?
    @State private var result: String?

    var body: some View {
        VStack(spacing: 14) {
            CameraPreview(session: model.scanner.camera.session)
                .frame(width: 400, height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                row("Match", live.map { Double($0.similarity) }, needed: Double(model.strictness.minimumSimilarity))
                row("Looks live", live?.realness, needed: model.strictness.minimumRealness)
            }
            Text(result ?? live.map { $0.missing.map { "Waiting: \($0.explanation)" } ?? "Would unlock" } ?? "Move into view")
                .font(.headline)
            HStack {
                Button("Test Again", action: begin)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear(perform: begin)
        .onDisappear { model.scanner.stop() }
    }

    private func row(_ title: String, _ value: Double?, needed: Double) -> some View {
        GridRow {
            Text(title)
            Text(value.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "–")
                .monospacedDigit().foregroundStyle((value ?? 0) >= needed ? Color.green : Color.primary)
            Text("needs \(needed.formatted(.number.precision(.fractionLength(2))))").foregroundStyle(.secondary)
        }
    }

    private func begin() {
        result = nil; live = nil
        model.scanner.scan(faces: model.faces, strictness: model.strictness, seconds: 30, keepGoing: true,
                           live: { live = $0 }, finished: { outcome in
            if case .failed(let text) = outcome { result = text } else { result = "Test ended" }
        })
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: NSView {
        let preview: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            preview = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            wantsLayer = true
            preview.videoGravity = .resizeAspectFill
            preview.backgroundColor = NSColor.black.cgColor
            // Like a mirror, which is what people expect.
            preview.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
            layer?.addSublayer(preview)
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            preview.bounds = bounds
            preview.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }

    func makeNSView(context: Context) -> PreviewView { PreviewView(session: session) }
    func updateNSView(_ view: PreviewView, context: Context) {}
}
