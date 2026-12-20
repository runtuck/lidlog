import CoreGraphics

/// Where the menu bar panel goes. Pure geometry, so it can be tested without a screen.
public enum PanelPlacement {
    public struct Screen: Sendable, Equatable {
        public var frame: CGRect
        public var visible: CGRect
        public init(frame: CGRect, visible: CGRect) {
            self.frame = frame
            self.visible = visible
        }
    }

    /// - Parameters:
    ///   - anchor: the status item's rect in screen coordinates, or nil. A menu bar manager can hide the item, which
    ///     moves it off screen or to a place that is not in the menu bar; then it is ignored.
    ///   - mouse: the pointer, used to pick the screen when there is no usable anchor.
    /// - Returns: a frame fully inside the chosen screen's visible area: under the icon when it is in the menu bar,
    ///   otherwise at the top right under the menu bar.
    public static func frame(size: CGSize, anchor: CGRect?, screens: [Screen], mouse: CGPoint,
                             gap: CGFloat = 4, margin: CGFloat = 8) -> CGRect {
        guard let fallback = screens.first else { return CGRect(origin: .zero, size: size) }
        let usableAnchor: (CGRect, Screen)? = anchor.flatMap { a in
            guard a.width > 0, a.height > 0 else { return nil }
            let mid = CGPoint(x: a.midX, y: a.midY)
            guard let s = screens.first(where: { $0.frame.contains(mid) }) else { return nil }
            // The menu bar is the strip above the visible area, or the top of the screen when the menu bar hides
            // itself (auto-hide, full-screen apps), where the visible area reaches the top.
            guard a.minY >= s.visible.maxY - 2 || a.maxY >= s.frame.maxY - 40 else { return nil }
            return (a, s)
        }
        let screen = usableAnchor?.1 ?? screens.first { $0.frame.contains(mouse) } ?? fallback
        let v = screen.visible
        let width = min(size.width, v.width - margin * 2)
        var top = v.maxY - gap
        var x: CGFloat
        if let (a, _) = usableAnchor {
            x = a.midX - width / 2
            top = min(a.minY, v.maxY) - gap
        } else {
            x = v.maxX - margin - width
        }
        x = max(v.minX + margin, min(x, v.maxX - margin - width))
        let height = max(0, min(size.height, top - v.minY - margin))
        return CGRect(x: x, y: top - height, width: width, height: height).integral
    }
}
