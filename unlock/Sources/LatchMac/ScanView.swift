import LatchCore
import SwiftUI

/// What the overlay shows. Nothing here has to announce changes: the view looks at it every frame.
@MainActor
final class ScanViewState {
    private(set) var phase = ScanArt.Phase.scanning
    private(set) var phaseStart: Double
    var island: Island
    private(set) var hint = ""
    private(set) var hintShown = Moving(0)

    static var now: Double { Date().timeIntervalSinceReferenceDate }
    var elapsed: Double { Self.now - phaseStart }

    init(calm: Bool) {
        phaseStart = Self.now
        island = Island(calm: calm)
        island.open(at: phaseStart)
    }
    func change(to phase: ScanArt.Phase) {
        phaseStart = Self.now
        self.phase = phase
        setHint(nil)
    }
    func setHint(_ text: String?) {
        if let text { hint = text }
        hintShown.move(to: text == nil ? 0 : 1, with: Spring(response: 0.4, damping: 1), at: Self.now)
    }
}

/// A black tile that swells out of the notch, or hangs from the top on Macs without one.
struct ScanView: View {
    let state: ScanViewState
    let notch: CGSize

    var body: some View {
        TimelineView(.animation) { timeline in
            let picture = Picture(state, notch: notch, at: timeline.date.timeIntervalSinceReferenceDate)
            Canvas { context, size in picture.draw(in: context, size: size) }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// One frame of the animation.
struct Picture: Sendable {
    /// Radius of the face's outline.
    static let radius = 41.0
    let art: ScanArt
    let tile: Island.Frame
    let hint: String
    let hintShown: Double
    let notchHeight: Double

    @MainActor
    init(_ state: ScanViewState, notch: CGSize, at time: Double) {
        art = ScanArt.at(state.phase, time: time - state.phaseStart, calm: state.island.calm)
        hint = state.hint
        hintShown = min(max(state.hintShown.value(at: time), 0), 1)
        notchHeight = notch.height
        let open = Vec2(max(notch.width + 36, 200), notch.height + 162 + 18 * hintShown)
        tile = state.island.frame(at: time, notch: Vec2(notch.width, notch.height), open: open, bounce: art.landing)
    }

    func draw(in base: GraphicsContext, size: CGSize) {
        var context = base
        context.translateBy(x: size.width / 2, y: 0)
        var edge = Path()
        edge.addLines(Island.outline(tile).map { CGPoint(x: $0.x, y: $0.y) })
        var closed = edge
        closed.closeSubpath()

        var shadow = context
        shadow.addFilter(.shadow(color: .black.opacity(0.35 * tile.openness), radius: 14, x: 0, y: 6))
        shadow.fill(closed, with: .color(.black))
        context.clip(to: closed)

        let accent = Self.color(art, light: 1)
        let content = min(max(tile.content, 0), 1)
        // Glass: light along the edge, brightest at the lower right, and a tint of what is shown.
        var rim = context
        rim.opacity = tile.openness
        rim.stroke(edge, with: .linearGradient(
            Gradient(stops: [.init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.14), location: 0.35),
                             .init(color: accent.opacity(0.22), location: 0.75), .init(color: .white.opacity(0.5), location: 1)]),
            startPoint: CGPoint(x: -tile.width / 2, y: 0), endPoint: CGPoint(x: tile.width / 2, y: tile.height)),
            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        context.fill(closed, with: .radialGradient(
            Gradient(colors: [accent.opacity(0.16 * art.glow * content), accent.opacity(0)]),
            center: CGPoint(x: 0, y: tile.height), startRadius: 0, endRadius: 120))

        guard content > 0.01 else { return }
        let middle = notchHeight + (tile.height - 18 * hintShown - notchHeight) / 2 - 2
        // A soft copy underneath glows, the sharp one on top comes into focus as the tile opens.
        var soft = context
        soft.opacity = content * art.glow
        soft.addFilter(.blur(radius: 9))
        soft.drawLayer { drawLines(in: $0, y: middle) }
        var sharp = context
        sharp.opacity = content
        if content < 0.99 { sharp.addFilter(.blur(radius: (1 - content) * 9)) }
        sharp.drawLayer { drawLines(in: $0, y: middle) }

        if hintShown > 0.01 {
            var text = context
            text.opacity = hintShown * content * 0.8
            text.draw(Text(hint).font(.system(size: 13, weight: .medium)).foregroundColor(.white),
                      at: CGPoint(x: 0, y: tile.height - 22), anchor: .center)
        }
    }

    private func drawLines(in base: GraphicsContext, y: Double) {
        let r = Self.radius * (0.55 + 0.45 * tile.content) * art.scale
        for line in art.lines {
            var context = base
            context.opacity = line.opacity
            var path = Path()
            path.addLines(line.points.map { CGPoint(x: $0.x * r + art.shift * Self.radius, y: y + $0.y * r) })
            if line.closed { path.closeSubpath() }
            context.stroke(path, with: .color(Self.color(art, light: line.light)),
                           style: StrokeStyle(lineWidth: line.width * r, lineCap: .round, lineJoin: .round))
        }
    }

    private static func color(_ art: ScanArt, light: Double) -> Color {
        let c = art.color(light: light)
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: 1)
    }
}
