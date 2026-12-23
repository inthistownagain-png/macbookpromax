import AppKit
import DockCore

@MainActor protocol DockViewDelegate: AnyObject {
    func dockClicked(_ index: Int)
    func dockHeld(_ index: Int)
    func dockMenu(_ index: Int?) -> NSMenu
    func dockMoved(from: Int, to: Int) -> Bool
    func dockDraggedOut(_ index: Int)
    func dockDropped(_ files: [URL], on index: Int?) -> Bool
}

struct TileContent {
    var image: NSImage?
    var face: TileFace?
    var label = ""
    var running = false
    var badge: String?
    /// Download progress on a folder.
    var progress: Double?
}

/// Draws the whole Dock and turns mouse events into tile actions.
final class DockView: NSView {
    weak var delegate: DockViewDelegate?
    var onMove: () -> Void = {}
    var tiles: [Tile] = []
    var specs: [TileSpec] = []
    var content: [TileContent] = []
    var settings = DockSettings()
    var base = 52.0
    /// Pointer position along the Dock, in view coordinates.
    var pointer: Double?
    /// 0...1, how far the magnification has eased in.
    var amount = 0.0
    /// 0 hidden, 1 fully on screen.
    var reveal = 1.0
    /// Extra height for a bouncing tile, by index.
    var bounce: [Int: Double] = [:]

    static let gap = 6.0, padding = 8.0, margin = 6.0
    private var pressed: Int?
    private var pressPoint = NSPoint.zero
    private var held = false, dragged = false, draggedOut = false
    private var holdTimer: Ticker?

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Geometry

    private var vertical: Bool { settings.position.isVertical }
    var peak: Double { settings.magnify ? max(base, settings.magnifiedSize * base / settings.iconSize) : base }
    /// Along a vertical Dock, tile 0 is at the top.
    func along(_ p: NSPoint) -> Double { vertical ? bounds.height - p.y : p.x }
    var frames: [TileFrame] {
        DockLayout.frames(specs, base: base, peak: peak, gap: Self.gap, center: (vertical ? bounds.height : bounds.width) / 2, pointer: pointer, amount: amount)
    }
    private var thickness: Double { base + Self.padding * 2 }
    private var slide: Double { (1 - reveal) * (thickness + Self.margin * 2) }

    /// Turns a span along the Dock and a depth from the screen edge into a rectangle.
    private func rect(start: Double, length: Double, depth: Double, height: Double) -> NSRect {
        let d = depth - slide
        switch settings.position {
        case .bottom: return NSRect(x: start, y: d, width: length, height: height)
        case .left: return NSRect(x: d, y: bounds.height - start - length, width: height, height: length)
        case .right: return NSRect(x: bounds.width - d - height, y: bounds.height - start - length, width: height, height: length)
        }
    }
    var barRect: NSRect {
        let f = frames
        guard let a = f.first, let b = f.last else { return .zero }
        return rect(start: a.start - Self.padding, length: b.end - a.start + Self.padding * 2, depth: Self.margin, height: thickness)
    }
    func tileRect(_ i: Int, _ f: [TileFrame]? = nil) -> NSRect {
        let f = f ?? frames
        guard f.indices.contains(i) else { return .zero }
        let height = specs[i].grows ? base * f[i].size / max(1, specs[i].ratio * base) : base
        return rect(start: f[i].start, length: f[i].size, depth: Self.margin + Self.padding + (bounce[i] ?? 0), height: height)
    }
    /// The bar plus any tile that has grown out of it.
    func contains(_ p: NSPoint) -> Bool {
        if barRect.insetBy(dx: -2, dy: -2).contains(p) { return true }
        let f = frames
        return f.indices.contains { tileRect($0, f).contains(p) }
    }
    private func index(at p: NSPoint) -> Int? {
        guard contains(p), let i = DockLayout.hit(frames, at: along(p), gap: Self.gap), tiles[i] != .divider else { return nil }
        return i
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard content.count == tiles.count, specs.count == tiles.count else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        let f = frames
        for i in tiles.indices {
            let r = tileRect(i, f), c = content[i]
            if tiles[i] == .divider {
                NSColor.labelColor.withAlphaComponent(0.25).setFill()
                (vertical ? NSRect(x: r.minX + 4, y: r.midY, width: r.width - 8, height: 1) : NSRect(x: r.midX, y: r.minY + 4, width: 1, height: r.height - 8)).fill()
                continue
            }
            if let face = c.face { draw(face, image: c.image, in: r) }
            else { c.image?.draw(in: r, from: .zero, operation: .sourceOver, fraction: i == pressed && !held ? 0.6 : 1) }
            if let p = c.progress { drawBar(p, in: NSRect(x: r.minX + 6, y: r.minY + 4, width: r.width - 12, height: 5)) }
            if c.running, settings.showIndicators { drawDot(f[i]) }
            if let b = c.badge { drawBadge(b, on: r) }
        }
        if let pointer, amount > 0.2, reveal > 0.9, let i = DockLayout.hit(f, at: pointer, gap: Self.gap), tiles[i] != .divider, !dragged {
            drawLabel(content[i].label, beside: tileRect(i, f))
        }
    }

    private func draw(_ face: TileFace, image: NSImage?, in r: NSRect) {
        let s = r.height, shape = NSBezierPath(roundedRect: r, xRadius: s * 0.22, yRadius: s * 0.22)
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        shape.fill()
        if let image {
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            let k = max(r.width / max(1, image.size.width), r.height / max(1, image.size.height))
            let size = NSSize(width: image.size.width * k, height: image.size.height * k)
            image.draw(in: NSRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        let wide = r.width > r.height * 1.3 && face.text != nil
        let symbolSize = wide ? s * 0.32 : face.text == nil ? s * 0.46 : s * 0.34
        let config = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .medium).applying(.init(paletteColors: [.labelColor]))
        if let icon = NSImage(systemSymbolName: face.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let c = wide ? NSPoint(x: r.minX + s * 0.34, y: r.midY) : NSPoint(x: r.midX, y: r.midY + (face.text == nil ? 0 : s * 0.13))
            icon.draw(in: NSRect(x: c.x - icon.size.width / 2, y: c.y - icon.size.height / 2, width: icon.size.width, height: icon.size.height))
        }
        if let text = face.text {
            if wide {
                let box = NSRect(x: r.minX + s * 0.62, y: r.minY, width: r.width - s * 0.72, height: r.height)
                let hasCaption = !(face.caption ?? "").isEmpty
                write(text, size: s * 0.26, weight: .semibold, color: .labelColor, in: box, centerY: hasCaption ? r.midY + s * 0.13 : r.midY)
                if hasCaption { write(face.caption!, size: s * 0.18, weight: .regular, color: .secondaryLabelColor, in: box, centerY: r.midY - s * 0.17) }
            } else {
                write(text, size: s * 0.2, weight: .semibold, color: .labelColor, in: r.insetBy(dx: 3, dy: 0), centerY: r.minY + s * 0.24, centered: true)
            }
        }
        if let v = face.fraction { drawBar(v, in: NSRect(x: r.minX + s * 0.18, y: r.minY + 3, width: r.width - s * 0.36, height: 3)) }
    }

    private func write(_ text: String, size: Double, weight: NSFont.Weight, color: NSColor, in box: NSRect, centerY: Double, centered: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = centered ? .center : .left
        let s = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
        let h = s.size().height
        s.draw(with: NSRect(x: box.minX, y: centerY - h / 2, width: box.width, height: h), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
    private func drawBar(_ v: Double, in r: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: r.width * min(1, max(0, v)), height: r.height), xRadius: r.height / 2, yRadius: r.height / 2).fill()
    }
    private func drawDot(_ f: TileFrame) {
        NSColor.labelColor.withAlphaComponent(0.7).setFill()
        NSBezierPath(ovalIn: rect(start: f.mid - 2, length: 4, depth: Self.margin + 2, height: 4)).fill()
    }
    private func drawBadge(_ text: String, on r: NSRect) {
        let s = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white])
        let size = s.size(), w = max(18, size.width + 10)
        let b = NSRect(x: r.maxX - w + 2, y: r.maxY - 16, width: w, height: 18)
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: b, xRadius: 9, yRadius: 9).fill()
        s.draw(at: NSPoint(x: b.midX - size.width / 2, y: b.midY - size.height / 2))
    }
    private func drawLabel(_ text: String, beside r: NSRect) {
        guard !text.isEmpty else { return }
        let s = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        let size = s.size(), w = size.width + 20, h = size.height + 8
        var b: NSRect
        switch settings.position {
        case .bottom: b = NSRect(x: r.midX - w / 2, y: r.maxY + 8, width: w, height: h)
        case .left: b = NSRect(x: r.maxX + 8, y: r.midY - h / 2, width: w, height: h)
        case .right: b = NSRect(x: r.minX - 8 - w, y: r.midY - h / 2, width: w, height: h)
        }
        b.origin.x = min(max(4, b.minX), max(4, bounds.width - w - 4))
        NSColor.windowBackgroundColor.withAlphaComponent(0.92).setFill()
        NSBezierPath(roundedRect: b, xRadius: 7, yRadius: 7).fill()
        s.draw(at: NSPoint(x: b.minX + 10, y: b.minY + 4))
    }

    // MARK: Mouse

    // A tracking area reports movement even though this window never becomes the active one.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { onMove() }
    override func mouseMoved(with event: NSEvent) { onMove() }
    override func mouseExited(with event: NSEvent) { onMove() }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        held = false; dragged = false; draggedOut = false
        pressed = index(at: p); pressPoint = p
        guard pressed != nil else { return }
        holdTimer = Ticker(0.4, repeats: false) { [weak self] in
            guard let self, let i = self.pressed, !self.dragged else { return }
            self.held = true
            self.needsDisplay = true
            self.delegate?.dockHeld(i)
        }
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let from = pressed, !held else { return }
        if !dragged, hypot(p.x - pressPoint.x, p.y - pressPoint.y) < 6 { return }
        holdTimer?.stop()
        dragged = true
        pointer = along(p)
        let depth: Double
        switch settings.position { case .bottom: depth = p.y; case .left: depth = p.x; case .right: depth = bounds.width - p.x }
        draggedOut = depth > thickness * 1.5
        (draggedOut ? NSCursor.disappearingItem : NSCursor.arrow).set()
        if !draggedOut, let to = DockLayout.hit(frames, at: along(p), gap: Self.gap), to != from, delegate?.dockMoved(from: from, to: to) == true { pressed = to }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        holdTimer?.stop()
        NSCursor.arrow.set()
        let i = pressed
        pressed = nil
        needsDisplay = true
        guard let i else { return }
        if dragged { dragged = false; if draggedOut { delegate?.dockDraggedOut(i) } }
        else if !held, index(at: convert(event.locationInWindow, from: nil)) == i { delegate?.dockClicked(i) }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = delegate?.dockMenu(index(at: convert(event.locationInWindow, from: nil))) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // MARK: Dropped files

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        pointer = along(convert(sender.draggingLocation, from: nil))
        needsDisplay = true
        return .generic
    }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !files.isEmpty else { return false }
        return delegate?.dockDropped(files, on: index(at: convert(sender.draggingLocation, from: nil))) ?? false
    }
}
