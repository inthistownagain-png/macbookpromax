import Foundation

/// Where the island sits. All rectangles use AppKit's bottom-left origin.
public struct NotchGeometry: Equatable, Sendable {
    public var screen: CGRect
    /// The hardware notch, or the pill drawn on Macs without one.
    public var notch: CGRect
    public var hasNotch: Bool

    public static let pillSize = CGSize(width: 180, height: 28)
    public static let activityWing: CGFloat = 92
    public static let openSize = CGSize(width: 640, height: 280)

    /// - Parameters:
    ///   - topInset: `NSScreen.safeAreaInsets.top`, zero without a notch.
    ///   - leftArea, rightArea: `NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea`.
    public init(screen: CGRect, topInset: CGFloat, leftArea: CGRect?, rightArea: CGRect?) {
        self.screen = screen
        if topInset > 0, let leftArea, let rightArea, rightArea.minX > leftArea.maxX {
            hasNotch = true
            notch = CGRect(x: leftArea.maxX, y: screen.maxY - topInset,
                           width: rightArea.minX - leftArea.maxX, height: topInset)
        } else {
            hasNotch = false
            notch = CGRect(x: screen.midX - Self.pillSize.width / 2, y: screen.maxY - Self.pillSize.height,
                           width: Self.pillSize.width, height: Self.pillSize.height)
        }
    }

    public enum Shape: Equatable, Sendable { case closed, activity, open }

    public func size(for shape: Shape) -> CGSize {
        switch shape {
        case .closed: return notch.size
        case .activity: return CGSize(width: notch.width + 2 * Self.activityWing, height: notch.height)
        case .open:
            return CGSize(width: min(Self.openSize.width, screen.width - 40), height: Self.openSize.height + notch.height)
        }
    }

    public func frame(for shape: Shape) -> CGRect {
        let s = size(for: shape)
        return CGRect(x: notch.midX - s.width / 2, y: screen.maxY - s.height, width: s.width, height: s.height)
    }

    /// The top row of pixels counts as inside: the pointer rests at exactly maxY
    /// when it is pushed against the edge, which CGRect.contains excludes.
    public func contains(_ point: CGPoint, shape: Shape, slop: CGFloat = 0) -> Bool {
        let f = frame(for: shape)
        return point.x >= f.minX - slop && point.x <= f.maxX + slop
            && point.y >= f.minY - slop && point.y <= screen.maxY + 1
    }
}
