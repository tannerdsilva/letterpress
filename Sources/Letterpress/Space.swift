// MARK: - Space

/// a fixed vertical gap that paints nothing. `Spacer` distributes horizontal
/// slack; `Space` holds a height — it is what vertical rhythm between a rule
/// and a paragraph needs inside a flat galley.
public struct Space: Mark {
    /// the vertical extent in points. a negative value is clamped to zero at
    /// measurement time.
    public let height: Double

    /// create a fixed vertical gap; `height` defaults to zero.
    public init(_ height: Double = 0) {
        self.height = height
    }

    /// paints nothing — a gap draws no content-stream operators.
    public func write(to renderer: inout Renderer) {}

    /// the size this gap occupies: zero width, `height` height (clamped to
    /// `>= 0` so a negative gap never reports a negative extent).
    public func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
        Size(width: 0, height: max(height, 0))
    }
}
