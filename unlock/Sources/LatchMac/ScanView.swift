import LatchCore
import SwiftUI

@MainActor
final class ScanViewState: ObservableObject {
    @Published var phase = ScanArt.Phase.scanning
    @Published var expanded = false
    @Published var hint: String?
    var phaseStart = Date()
}

/// A black tile that grows out of the notch, or hangs from the top on Macs without one.
struct ScanView: View {
    @ObservedObject var state: ScanViewState
    let notch: CGSize

    static let tile = CGSize(width: 176, height: 138)

    var body: some View {
        let open = CGSize(width: max(Self.tile.width, notch.width), height: notch.height + Self.tile.height)
        ZStack(alignment: .bottom) {
            UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 34 : 9, bottomTrailingRadius: state.expanded ? 34 : 9,
                                   style: .continuous)
                .fill(.black)
            VStack(spacing: 6) {
                drawing.frame(width: 84, height: 84)
                Text(state.hint ?? " ").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.75))
            }
            .padding(.bottom, 12)
            .opacity(state.expanded ? 1 : 0)
        }
        .frame(width: state.expanded ? open.width : notch.width, height: state.expanded ? open.height : notch.height)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var drawing: some View {
        TimelineView(.animation) { timeline in
            let art = ScanArt.at(state.phase, time: timeline.date.timeIntervalSince(state.phaseStart))
            Canvas { context, size in Self.draw(art, in: context, size: size) }
        }
    }

    nonisolated static func draw(_ art: ScanArt, in base: GraphicsContext, size: CGSize) {
        let r = min(size.width, size.height) / 2 * 0.88
        var context = base
        context.translateBy(x: size.width / 2 + art.shake * r, y: size.height / 2)
        let isFailure = art.smile < 1
        let color = isFailure ? Color(red: 1, green: 0.62, blue: 0.35) : Color(red: 0.55, green: 0.95, blue: 0.55)
        let shading = GraphicsContext.Shading.color(color)
        func line(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width * r, lineCap: .round, lineJoin: .round) }

        for ring in art.rings where ring.opacity > 0.01 {
            var layer = context
            layer.opacity = ring.opacity
            layer.rotate(by: .radians(ring.rotation))
            layer.stroke(Path(ellipseIn: CGRect(x: -r * ring.squash, y: -r, width: 2 * r * ring.squash, height: 2 * r)),
                         with: shading, style: line(ring.lineWidth))
        }
        if art.faceOpacity > 0.01 {
            var layer = context
            layer.opacity = art.faceOpacity
            var face = Path()
            for x in [-0.33, 0.33] {
                face.move(to: CGPoint(x: x * r, y: -0.3 * r))
                face.addLine(to: CGPoint(x: x * r, y: -0.12 * r))
            }
            face.move(to: CGPoint(x: -0.4 * r, y: 0.3 * r))
            face.addQuadCurve(to: CGPoint(x: 0.4 * r, y: 0.3 * r), control: CGPoint(x: 0, y: (0.3 + 0.44 * art.smile) * r))
            layer.stroke(face, with: shading, style: line(0.1))
        }
        if art.tick > 0.01 {
            var tick = Path()
            tick.move(to: CGPoint(x: -0.38 * r, y: 0.04 * r))
            tick.addLine(to: CGPoint(x: -0.1 * r, y: 0.34 * r))
            tick.addLine(to: CGPoint(x: 0.42 * r, y: -0.3 * r))
            context.stroke(tick.trimmedPath(from: 0, to: art.tick), with: shading, style: line(0.11))
        }
    }
}
