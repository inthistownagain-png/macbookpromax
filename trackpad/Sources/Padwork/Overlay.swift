import AppKit
import PadCore
import SwiftUI

@MainActor
final class OverlayState: ObservableObject {
    @Published var layout = PadLayout(name: "")
    @Published var zones = GestureEngine.Zones()
    @Published var aspect = 1.6
    @Published var fingers: [PadPoint] = []
    @Published var stroke: [PadPoint] = []
    @Published var highlightedButton: Int?
    @Published var activeEdge: PadEdge?
    @Published private(set) var message = ""
    @Published private(set) var value: Double?

    func show(_ message: String, value: Double? = nil) {
        self.message = message
        self.value = value
    }

    func reset(_ layout: PadLayout, zones: GestureEngine.Zones) {
        self.layout = layout
        self.zones = zones
        fingers = []
        stroke = []
        highlightedButton = nil
        activeEdge = nil
        show(layout.name)
    }
}

/// Shows the pad's map without taking focus from the app in front.
@MainActor
final class OverlayController {
    let state = OverlayState()
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: OverlayView(state: state))
        return panel
    }()

    func open(layout: PadLayout, zones: GestureEngine.Zones, visible: Bool) {
        state.reset(layout, zones: zones)
        guard visible else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 32))
        }
        panel.orderFrontRegardless()
    }

    func close() { panel.orderOut(nil) }
}

struct OverlayView: View {
    @ObservedObject var state: OverlayState

    var body: some View {
        VStack(spacing: 12) {
            header
            GeometryReader { proxy in pad(proxy.size) }
                .aspectRatio(state.aspect, contentMode: .fit)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(12)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(state.message).font(.headline).lineLimit(2)
            Spacer(minLength: 0)
            if let value = state.value {
                ProgressView(value: value).frame(width: 140)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().frame(width: 48, alignment: .trailing)
            }
        }
        .frame(height: 36)
    }

    private func pad(_ size: CGSize) -> some View {
        let zones = state.zones
        let buttons = state.layout.buttons
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.06))
            strip(.left, CGRect(x: 0, y: 0, width: size.width * zones.edgeWidth, height: size.height))
            strip(.right, CGRect(x: size.width * (1 - zones.edgeWidth), y: 0,
                                 width: size.width * zones.edgeWidth, height: size.height))
            strip(.bottom, CGRect(x: size.width * zones.edgeWidth, y: size.height * (1 - zones.bottomHeight),
                                  width: size.width * (1 - 2 * zones.edgeWidth), height: size.height * zones.bottomHeight))
            ForEach(Array(buttons.enumerated()), id: \.element.id) { index, button in
                let width = size.width / CGFloat(buttons.count)
                Text(button.label)
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(state.highlightedButton == index ? Color.white : Color.primary)
                    .frame(width: width - 4, height: size.height * zones.buttonHeight - 4)
                    .background(state.highlightedButton == index ? AnyShapeStyle(Color.accentColor)
                                                                 : AnyShapeStyle(.background),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .offset(x: CGFloat(index) * width + 2, y: 2)
            }
            Path { path in
                let points = state.stroke.map {
                    CGPoint(x: $0.x / state.aspect * size.width, y: (1 - $0.y) * size.height)
                }
                path.addLines(points)
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            ForEach(Array(state.fingers.enumerated()), id: \.offset) { _, finger in
                Circle().fill(Color.accentColor.opacity(0.35))
                    .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.5))
                    .frame(width: 26, height: 26)
                    .position(x: finger.x * size.width, y: (1 - finger.y) * size.height)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func strip(_ edge: PadEdge, _ rect: CGRect) -> some View {
        if let slider = state.layout[edge] {
            // The side strips run under the buttons, so their labels sit in the part that is free.
            let top = edge == .bottom || state.layout.buttons.isEmpty ? 0 : rect.height * state.zones.buttonHeight
            let height = rect.height - top
            Text(slider.target.title)
                .font(.caption)
                .lineLimit(1)
                .fixedSize()
                .rotationEffect(.degrees(edge == .bottom ? 0 : -90))
                .frame(width: rect.width, height: height)
                .background(Color.accentColor.opacity(state.activeEdge == edge ? 0.35 : 0.10))
                .offset(x: rect.minX, y: rect.minY + top)
        }
    }
}
