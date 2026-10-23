// MARK: - KeepTogether

/// lays its children out as a column and refuses to break inside itself.
///
/// a `VStack` splits between children; `KeepTogether` moves whole to the next
/// page when it does not fit, and — like any other atomic mark — overflows
/// visibly (and is reported through `PaginationWarning`) when it cannot fit
/// even on an empty page. it is never split and never dropped.
///
///     KeepTogether(spacing: 8) {
///         Text("name").font(.helveticaBold, size: 14)
///         Text("address line one").font(.helvetica, size: 12)
///         Text("address line two").font(.helvetica, size: 12)
///     }
public struct KeepTogether: Mark {
    /// cross-axis (horizontal) alignment of the children.
    public let alignment: TextAlignment
    /// vertical points between adjacent children.
    public let spacing: Double
    /// the children, in declaration order.
    public let children: [any Mark]

    /// create a column that cannot split; `content` is the child list.
    public init(alignment: TextAlignment = .leading, spacing: Double = 0,
                @MarkBuilder content: () -> [any Mark]) {
        self.alignment = alignment
        self.spacing = spacing
        self.children = content()
    }

    /// emit the wrapped stack's operators.
    public func write(to renderer: inout Renderer) {
        stack.write(to: &renderer)
    }

    /// the size this column occupies — identical to the equivalent `VStack`,
    /// because measurement is a pure function of the same inputs.
    public func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
        stack.sizeThatFits(proposal, in: &context)
    }

    /// the stack this column delegates to; deliberately not stored, so
    /// `write` and `sizeThatFits` always measure and draw from the same
    /// value.
    private var stack: VStack {
        VStack(alignment: alignment, spacing: spacing, children: children)
    }
}

extension VStack {
    /// wrap this stack in a `KeepTogether` so it cannot be split across pages.
    ///
    /// the result draws and measures exactly like this stack, but the
    /// paginator treats it as atomic: it moves whole to the next page when it
    /// does not fit, and overflows visibly (reported through
    /// `PaginationWarning`) when it cannot fit even on an empty page.
    public func keepTogether() -> KeepTogether {
        KeepTogether(alignment: alignment, spacing: spacing) {
            children
        }
    }
}
