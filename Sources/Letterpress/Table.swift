// MARK: - ColumnAlignment

/// the horizontal alignment of cell text within a column.
public enum ColumnAlignment: Sendable {
    /// the position is the left edge of the text.
    case leading
    /// the position is the horizontal center of the text.
    case center
    /// the position is the right edge of the text.
    case trailing
}

// MARK: - TableColumn

/// the description of one column: its label, alignment, and relative weight.
///
/// `weight` is part of the column model so callers can describe how much of
/// the measure a column claims. the v1 sizing is content-driven: every column
/// is at least as wide as its widest unbreakable token, and leftover space is
/// distributed so the table fills its measure without clipping content.
public struct TableColumn: Sendable {
    /// the column's label.
    public var label: String
    /// the horizontal alignment of cell text in this column.
    public var alignment: ColumnAlignment
    /// the column's relative weight; a higher weight claims more space.
    public var weight: Double

    /// create a column.
    public init(label: String, alignment: ColumnAlignment = .leading, weight: Double = 1) {
        self.label = label
        self.alignment = alignment
        self.weight = max(weight, 0)
    }
}

// MARK: - TableCell

/// one cell of a table: the inline runs its text parses into.
///
/// a cell reuses the inline model — a run list, exactly like a paragraph — so
/// emphasis, code spans, and links inside a cell parse and render the same way
/// they do everywhere else.
public typealias TableCell = [InlineRun]

// MARK: - TableStyle

/// the typographic theme a table renders under.
///
/// every size is in points; `lineHeight` is a multiple of the font size.
public struct TableStyle: Sendable {
    /// the body point size.
    public var size: Double
    /// the padding inside every cell, on all four sides.
    public var padding: Double
    /// the line advance as a multiple of `size`.
    public var lineHeight: Double
    /// the regular (roman) face for body cells.
    public var regular: Font
    /// the bold face for header cells.
    public var bold: Font
    /// the monospace face for code runs.
    public var mono: Font
    /// the body text color.
    public var ink: Color
    /// the code run color.
    public var code: Color
    /// the tint painted behind the header row.
    public var headerFill: Color
    /// the color of body-row separator rules.
    public var rule: Color
    /// the color of the header accent rule.
    public var headerRule: Color

    /// create a style.
    public init(
        size: Double,
        padding: Double,
        lineHeight: Double,
        regular: Font,
        bold: Font,
        mono: Font,
        ink: Color,
        code: Color,
        headerFill: Color,
        rule: Color,
        headerRule: Color
    ) {
        self.size = size
        self.padding = padding
        self.lineHeight = lineHeight
        self.regular = regular
        self.bold = bold
        self.mono = mono
        self.ink = ink
        self.code = code
        self.headerFill = headerFill
        self.rule = rule
        self.headerRule = headerRule
    }
}

// MARK: - Table

/// a table: weighted columns, rich cells, a header row repeated on every
/// split piece, and one column geometry shared by all pieces.
///
/// `rows[0]` is the header row; the remaining rows are body rows. the header
/// is drawn on the fitting piece and repeated on the runover, so every page
/// of a split table shows the same columns and the same header.
///
/// cells wrap through the same measured wrap `RichParagraph` uses (word by
/// word, per-cell font and colour), so a cell grows its row rather than
/// overflowing. breakable between body rows: a table taller than a page
/// continues on the next with its header repeated. a single row taller than
/// the space a page has left breaks at a cell line boundary instead of being
/// clipped, so a table no longer loses content to one outsized row.
public struct Table: Mark {
    /// the columns, left to right.
    public var columns: [TableColumn]
    /// the rows, top to bottom; `rows[0]` is the header row and is repeated
    /// on every split piece, the rest are body rows.
    public var rows: [[TableCell]]
    /// the style the table renders under.
    public var style: TableStyle
    /// the measure the table fills.
    public var width: Double

    /// the column geometry a split piece carries, so every page of one table
    /// shares one column set instead of re-deriving it from whichever rows
    /// happened to land on that page.
    var laidColumns: [Double]? = nil
    /// body rows already wrapped, carried by a split piece so a break lands on
    /// exactly the lines the whole table would have drawn.
    var laidRows: [RowLayout]? = nil

    /// the header row, repeated on every split piece.
    public var header: [TableCell] {
        rows.first ?? []
    }
    /// the body rows, top to bottom.
    public var body: [[TableCell]] {
        Array(rows.dropFirst())
    }

    /// create a table; `rows[0]` is the header row.
    public init(columns: [TableColumn], rows: [[TableCell]], style: TableStyle, width: Double) {
        self.columns = columns
        self.rows = rows
        self.style = style
        self.width = width
    }

    /// create a split piece carrying pre-laid geometry; internal so the
    /// markdown layer cannot hand back arbitrary geometry, but the core can.
    init(
        columns: [TableColumn], rows: [[TableCell]], style: TableStyle, width: Double,
        laidColumns: [Double]?, laidRows: [RowLayout]?
    ) {
        self.columns = columns
        self.rows = rows
        self.style = style
        self.width = width
        self.laidColumns = laidColumns
        self.laidRows = laidRows
    }

    // MARK: layout model

    /// one laid-out row: the wrapped lines of each cell, and the row's height.
    public struct RowLayout: Sendable {
        /// the wrapped lines of each cell, as placed words.
        public let lines: [[[RichParagraph.Placed]]]
        /// the row's height in points.
        public let height: Double
    }

    /// the column count the header defines.
    private var columnCount: Int { max(columns.count, header.count, 1) }

    /// the alignment for a column, defaulting to leading.
    private func alignment(_ index: Int) -> ColumnAlignment {
        index < columns.count ? columns[index].alignment : .leading
    }

    /// the alignment factor: 0 leading, 0.5 centre, 1 trailing.
    private func factor(_ alignment: ColumnAlignment) -> Double {
        switch alignment {
        case .leading: return 0
        case .center: return 0.5
        case .trailing: return 1
        }
    }

    /// the font a cell runs under: header cells are bold, body cells regular.
    private func font(for run: InlineRun, bold: Bool) -> Font {
        let bold = bold || run.traits.contains(.bold)
        if run.traits.contains(.code) {
            return style.mono
        }
        return bold ? style.bold : style.regular
    }

    /// the ink a cell runs under: code runs keep their own colour.
    private func ink(for run: InlineRun) -> Color {
        run.traits.contains(.code) ? style.code : style.ink
    }

    /// the single-line width of a cell, for sizing its column.
    private func naturalWidth(_ runs: [InlineRun], bold: Bool) -> Double {
        runs.reduce(0) { total, run in
            total + font(for: run, bold: bold).width(of: run.text, size: style.size)
        }
    }

    /// the widest single token in a cell that cannot break inside itself, for
    /// the column's floor.
    ///
    /// the wrap breaks a token only when the column is narrower than the token,
    /// so a column at least as wide as its widest token never wraps one — which
    /// is what keeps a three-character id (`T13`) from setting as `T1` / `3`.
    private func widestToken(_ runs: [InlineRun], bold: Bool) -> Double {
        var widest = 0.0
        for run in runs where run.text != "\n" {
            let font = font(for: run, bold: bold)
            for token in run.text.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                widest = max(widest, font.width(of: String(token), size: style.size))
            }
        }
        return widest
    }

    /// the wrapped lines of one cell, through the same wrap `RichParagraph` uses.
    private func laidOut(_ runs: [InlineRun], columnWidth: Double, bold: Bool) -> [[RichParagraph.Placed]] {
        let styled = bold
            ? runs.map { InlineRun($0.text, traits: $0.traits.union(.bold), url: $0.url) }
            : runs
        return RichParagraph(
            styled,
            style: RichTextStyle(
                size: style.size,
                lineHeight: style.lineHeight,
                regular: style.regular,
                bold: style.bold,
                italic: style.regular,
                boldItalic: style.bold,
                code: style.mono,
                color: style.ink,
                codeColor: style.code,
                breaksLongWords: true
            )
        ).lines(inWidth: max(columnWidth, 1))
    }

    /// column widths including padding: proportional to content, capped so one
    /// wide cell cannot starve its neighbours, then dilated to fill the column.
    private func columnWidths(inWidth width: Double) -> [Double] {
        let count = columnCount
        var natural = [Double](repeating: 0, count: count)
        var tokens = [Double](repeating: 0, count: count)
        for (column, cell) in header.enumerated() where column < count {
            natural[column] = max(natural[column], naturalWidth(cell, bold: true))
            tokens[column] = max(tokens[column], widestToken(cell, bold: true))
        }
        for row in body {
            for (column, cell) in row.enumerated() where column < count {
                natural[column] = max(natural[column], naturalWidth(cell, bold: false))
                tokens[column] = max(tokens[column], widestToken(cell, bold: false))
            }
        }
        natural = natural.map { $0 + 2 * style.padding }

        let cap = width * 0.6
        var widths = natural.map { min($0, cap) }
        let total = widths.reduce(0, +)

        if total > width, total > 0 {
            // the capped naturals are wider than the column: shrink them all
            // proportionally so the table never runs past the page edge.
            let scale = width / total
            widths = widths.map { $0 * scale }
        } else {
            var remaining = width - total
            var rounds = 0
            while remaining > 0.5, rounds < 64 {
                rounds += 1
                let free = widths.indices.filter { widths[$0] < width - 0.01 }
                guard !free.isEmpty else { break }
                let share = remaining / Double(free.count)
                var progressed = false
                for index in free {
                    let add = min(share, max(width - widths[index], 0))
                    if add > 0.01 {
                        widths[index] += add
                        remaining -= add
                        progressed = true
                    }
                }
                if !progressed { break }
            }
        }
        return floored(widths, inWidth: width, tokens: tokens)
    }

    /// raise every column to a working minimum so a short cell (`C1`, `#`)
    /// cannot collapse and break mid-token; the difference comes off the
    /// wider columns, in proportion to their width.
    ///
    /// the minimum is the column's own widest unbreakable token, so a column
    /// wide enough to set its token whole keeps it whole. it is capped at an
    /// equal share of the table, because a token wider than that must break
    /// somewhere and starving the neighbouring columns is the worse evil. if
    /// the raised floors no longer fit, the set is scaled back rather than let
    /// the table run past the page edge.
    private func floored(_ widths: [Double], inWidth width: Double, tokens: [Double]) -> [Double] {
        let count = max(widths.count, 1)
        let share = width / Double(count)
        let base = min(30, share)
        var minimums = [Double](repeating: base, count: count)
        for index in minimums.indices where index < tokens.count {
            // the half point is slack for the wrap's own comparison, so a
            // column exactly as wide as its token does not break it.
            minimums[index] = max(base, min(tokens[index] + 2 * style.padding + 0.5, share))
        }
        var result = widths
        var deficit = 0.0
        for index in result.indices where result[index] < minimums[index] {
            deficit += minimums[index] - result[index]
            result[index] = minimums[index]
        }
        if deficit > 0 {
            let donors = result.indices.filter { result[$0] > minimums[$0] + 0.01 }
            let donorTotal = donors.reduce(0.0) { $0 + result[$1] }
            if donorTotal > 0 {
                let snapshot = result
                for index in donors {
                    result[index] = snapshot[index] - deficit * (snapshot[index] / donorTotal)
                }
            }
        }
        let total = result.reduce(0, +)
        guard total > width, total > 0 else { return result }
        return result.map { $0 * (width / total) }
    }

    private struct TableLayout: Sendable {
        let columnX: [Double]
        let columnWidths: [Double]
        let header: RowLayout
        let rows: [RowLayout]
        var height: Double { header.height + rows.reduce(0) { $0 + $1.height } }
    }

    private func layout(inWidth width: Double) -> TableLayout {
        let widths = laidColumns ?? columnWidths(inWidth: width)
        var columnX: [Double] = []
        var cursor = 0.0
        for columnWidth in widths {
            columnX.append(cursor)
            cursor += columnWidth
        }
        let contentWidths = widths.map { max($0 - 2 * style.padding, 1) }

        func row(_ cells: [TableCell], bold: Bool) -> RowLayout {
            var lines: [[[RichParagraph.Placed]]] = []
            var lineCount = 1
            for (column, contentWidth) in contentWidths.enumerated() {
                let runs = column < cells.count ? cells[column] : []
                let laid = laidOut(runs, columnWidth: contentWidth, bold: bold)
                lines.append(laid)
                lineCount = max(lineCount, laid.count)
            }
            let height = Double(lineCount) * style.size * style.lineHeight + 2 * style.padding
            return RowLayout(lines: lines, height: height)
        }

        return TableLayout(
            columnX: columnX,
            columnWidths: widths,
            header: row(header, bold: true),
            rows: laidRows ?? body.map { row($0, bold: false) }
        )
    }

    // MARK: Mark

    public func write(to renderer: inout Renderer) {
        let model = layout(inWidth: width)
        Rect(x: 0, y: 0, width: width, height: model.header.height)
            .fill(style.headerFill)
            .write(to: &renderer)

        var y = 0.0
        draw(model.header, at: y, model: model, renderer: &renderer)
        y += model.header.height
        // the header sits on an accent rule and the body rows are separated
        // by hairlines only — no vertical grid, so the table reads as text
        // rather than as a spreadsheet.
        Line(from: Point(x: 0, y: y), to: Point(x: width, y: y))
            .stroke(style.headerRule, width: 1.2)
            .write(to: &renderer)

        for row in model.rows {
            draw(row, at: y, model: model, renderer: &renderer)
            y += row.height
            Line(from: Point(x: 0, y: y), to: Point(x: width, y: y))
                .stroke(style.rule, width: 0.5)
                .write(to: &renderer)
        }
    }

    private func draw(_ row: RowLayout, at top: Double, model: TableLayout, renderer: inout Renderer) {
        for (column, lines) in row.lines.enumerated() {
            let contentWidth = max(model.columnWidths[column] - 2 * style.padding, 1)
            let originX = model.columnX[column] + style.padding
            let factor = factor(alignment(column))
            for (lineIndex, line) in lines.enumerated() {
                let lineWidth = line.map { $0.x + $0.font.width(of: $0.text, size: style.size) }.max() ?? 0
                let offset = (contentWidth - lineWidth) * factor
                drawPlacedLine(
                    line, originX: originX + offset,
                    lineTop: top + style.padding + Double(lineIndex) * style.size * style.lineHeight,
                    size: style.size, tracking: 0, renderer: &renderer)
            }
        }
    }

    public func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
        Size(width: width, height: layout(inWidth: width).height)
    }

    /// break the table so the fitting piece occupies at most `available` points
    /// at `width`, repeating the header on the runover.
    ///
    /// the break lands between body rows when it can. when it cannot — a single
    /// row is taller than the space the page has left — that row is split at a
    /// cell line boundary instead: a row is only unbreakable until the
    /// alternative is losing it. `nil` only when nothing can be made to fit, so
    /// the paginator can still report what it places whole.
    public func split(available: Double, width splitWidth: Double, in context: inout MeasureContext) -> (fits: AnyMark, runover: AnyMark)? {
        let model = layout(inWidth: splitWidth)
        guard !model.rows.isEmpty, model.header.height < available else { return nil }

        var used = model.header.height
        var take = 0
        for row in model.rows {
            if used + row.height <= available + 0.001 {
                used += row.height
                take += 1
            } else {
                break
            }
        }

        // whole rows fit below the header and rows remain: break between them.
        if take >= 1, take < model.rows.count {
            return piecePair(
                head: Array(model.rows[0 ..< take]),
                tail: Array(model.rows[take...]),
                columns: model.columnWidths,
                width: splitWidth)
        }
        // every row fits: there is nothing to break.
        guard take == 0 else { return nil }

        // not one whole row fits below the header, because the first row is
        // taller than the box. split that row and carry the rest of it into the
        // runover behind the repeated header, rather than clipping it.
        guard let pieces = splitRow(model.rows[0], into: available - model.header.height) else {
            return nil
        }
        var tail = [pieces.tail]
        tail.append(contentsOf: model.rows.dropFirst())
        return piecePair(head: [pieces.head], tail: tail, columns: model.columnWidths, width: splitWidth)
    }

    /// split one laid row so its head fits `room` points: the leading lines of
    /// every cell stay and the rest travel on. `nil` when the row cannot
    /// usefully break — not one line fits, or the break would leave nothing.
    private func splitRow(_ row: RowLayout, into room: Double) -> (head: RowLayout, tail: RowLayout)? {
        let lineStep = style.size * style.lineHeight
        let capacity = Int((((room - 2 * style.padding) / lineStep) + 1e-9).rounded(.down))
        let total = row.lines.map(\.count).max() ?? 0
        let take = min(capacity, total - 1)
        guard take >= 1, take < total else { return nil }
        let extent = { (lines: Int) in Double(lines) * lineStep + 2 * style.padding }
        return (
            RowLayout(lines: row.lines.map { Array($0.prefix(take)) }, height: extent(take)),
            RowLayout(lines: row.lines.map { Array($0.dropFirst(take)) }, height: extent(total - take))
        )
    }

    /// the two halves of a split, each carrying the geometry the whole table
    /// was laid out with, so the columns line up across the break.
    private func piecePair(
        head: [RowLayout], tail: [RowLayout], columns: [Double], width: Double
    ) -> (fits: AnyMark, runover: AnyMark) {
        (
            AnyMark(piece(laid: head, columns: columns, width: width)),
            AnyMark(piece(laid: tail, columns: columns, width: width))
        )
    }

    private func piece(laid bodyRows: [RowLayout], columns: [Double], width: Double) -> Table {
        Table(
            columns: self.columns,
            rows: [self.header],
            style: style,
            width: width,
            laidColumns: columns,
            laidRows: bodyRows
        )
    }
}
