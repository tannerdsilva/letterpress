// MARK: - RichTextStyle

/// the faces and metrics one rich paragraph renders under.
///
/// a paragraph is built from `InlineRun`s; each run selects its face from the
/// style's bold/italic/code fonts, and its paint from the style's colours.
/// `tracking`, `justify`, and `breaksLongWords` are folded into the wrap so
/// measurement and drawing read the same numbers.
public struct RichTextStyle: Sendable {
    /// the point size.
    public var size: Double
    /// the line advance as a multiple of `size`.
    public var lineHeight: Double
    /// the regular (roman) face.
    public var regular: Font
    /// the bold face.
    public var bold: Font
    /// the italic face.
    public var italic: Font
    /// the bold-italic face.
    public var boldItalic: Font
    /// the monospace face for code runs.
    public var code: Font
    /// the body text color.
    public var color: Color
    /// the color hyperlink runs paint in.
    public var linkColor: Color
    /// the color code runs paint in.
    public var codeColor: Color
    /// extra advance added after every character, in points — the `Tc` the
    /// wrap folds into both the glyph model and the content stream.
    public var tracking: Double
    /// whether wrap-broken lines are opened out to the measure.
    public var justify: Bool
    /// the widest a justified word space may open, as a multiple of the
    /// natural advance. a line that would need more is left ragged.
    public var justificationLimit: Double
    /// break a single word wider than the measure instead of letting it run
    /// past the column edge. off by default; a table cell turns it on so no
    /// cell text is ever silently clipped.
    public var breaksLongWords: Bool

    /// create a style. `linkColor` and `codeColor` default to a restrained
    /// blue and a dark grey; `tracking`, `justify`, `justificationLimit`,
    /// and `breaksLongWords` default to off.
    public init(
        size: Double,
        lineHeight: Double,
        regular: Font,
        bold: Font,
        italic: Font,
        boldItalic: Font,
        code: Font,
        color: Color,
        linkColor: Color = Color(hex: 0x15549A),
        codeColor: Color = Color(hex: 0x2B3440),
        tracking: Double = 0,
        justify: Bool = false,
        justificationLimit: Double = 1.7,
        breaksLongWords: Bool = false
    ) {
        self.size = size
        self.lineHeight = lineHeight
        self.regular = regular
        self.bold = bold
        self.italic = italic
        self.boldItalic = boldItalic
        self.code = code
        self.color = color
        self.linkColor = linkColor
        self.codeColor = codeColor
        self.tracking = tracking
        self.justify = justify
        self.justificationLimit = justificationLimit
        self.breaksLongWords = breaksLongWords
    }
}

// MARK: - RichParagraph

/// flowing runs of mixed emphasis that wrap at the proposed width and split
/// across pages by line, without losing text or orphaning a line.
///
/// each run keeps its own font and colour through the wrap, so a bold phrase
/// mid-paragraph sets in the bold face and a code span sets in monospace.
/// a `\n` run forces a fresh line. a word wider than the measure is cut
/// rather than overflowed. `orphans`/`widows` keep a page break from
/// stranding a lone line at either end.
///
///     RichParagraph([
///         InlineRun("this is ", traits: []),
///         InlineRun("bold", traits: [.bold]),
///         InlineRun(" and this is ", traits: []),
///         InlineRun("`code`", traits: [.code]),
///     ], style: style)
///
/// the paragraph wraps at `renderer.proposedSize.width` while writing and at
/// `proposal.width` while measuring, so measure and render cannot disagree.
public struct RichParagraph: Mark {
    /// the runs to lay out.
    public let runs: [InlineRun]
    /// the style the runs render under.
    public let style: RichTextStyle
    /// the column width the paragraph wraps at; `nil` means the proposal's
    /// width while measuring, and `renderer.proposedSize.width` while writing.
    public let width: Double?
    /// the fewest lines a break may leave at the bottom of a page.
    public let orphans: Int
    /// the fewest lines a break may carry to the top of the next page.
    public let widows: Int

    /// create a rich paragraph from `runs`, laid out under `style`.
    public init(
        _ runs: [InlineRun],
        style: RichTextStyle,
        orphans: Int = 2,
        widows: Int = 2
    ) {
        self.runs = runs
        self.style = style
        self.width = nil
        self.orphans = max(orphans, 1)
        self.widows = max(widows, 1)
    }

    /// create a rich paragraph that wraps at `width`, laid out under `style`.
    public init(
        _ runs: [InlineRun],
        width: Double,
        style: RichTextStyle,
        orphans: Int = 2,
        widows: Int = 2
    ) {
        self.runs = runs
        self.style = style
        self.width = width
        self.orphans = max(orphans, 1)
        self.widows = max(widows, 1)
    }

    /// the width the wrap measures against: the authored width when set,
    /// else the proposal's width when finite, else unbounded.
    private func measureWidth(_ proposal: ProposedSize) -> Double {
        if let width { return width }
        return proposal.width ?? .greatestFiniteMagnitude
    }

    /// the width the wrap draws against: the authored width when set,
    /// else the renderer's current proposal width, else unbounded.
    private func drawWidth(_ renderer: Renderer) -> Double {
        if let width { return width }
        return renderer.proposedSize.width ?? .greatestFiniteMagnitude
    }

    /// one word placed on a line at `x` points from the column's left edge.
    public struct Placed: Sendable {
        /// the word's text.
        public let text: String
        /// the face the word sets in.
        public let font: Font
        /// the ink the word paints in.
        public let color: Color
        /// the distance from the column's left edge.
        public let x: Double
        /// whether a space advance sits before this word — the only gaps
        /// justification is allowed to open.
        public var gapBefore: Bool = false
        /// whether a rule is drawn through the word — `~~struck~~`.
        public var struck: Bool = false

        /// create a placed word.
        public init(
            text: String, font: Font, color: Color, x: Double,
            gapBefore: Bool = false, struck: Bool = false
        ) {
            self.text = text
            self.font = font
            self.color = color
            self.x = x
            self.gapBefore = gapBefore
            self.struck = struck
        }
    }

    /// the advance of `text` in `font` at `style.size`, including the
    /// tracking the wrap folds in after every character but the last.
    public func advance(_ text: String, _ font: Font) -> Double {
        font.width(of: text, size: style.size)
            + style.tracking * Double(max(text.count - 1, 0))
    }

    /// the width the wrap measures against: the proposal when finite, else
    /// unbounded (one line).
    public func wrapWidth(_ proposal: ProposedSize) -> Double {
        proposal.width ?? .greatestFiniteMagnitude
    }

    /// greedy word wrap over the run list; a `\n` run forces a fresh line.
    ///
    /// the wrap bakes its refinements into the placed words themselves, so
    /// measurement and drawing read the same numbers: `tracking` opens both
    /// the glyphs and the word gap, and `justify` opens every line the wrap
    /// itself broke out to the measure — never a line a `\n` or the end of
    /// the paragraph closed.
    public func lines(inWidth width: Double) -> [[Placed]] {
        var result: [[Placed]] = []
        var broke: [Bool] = []
        var current: [Placed] = []
        var x = 0.0
        var pendingSpace = false
        let spaceWidth = style.regular.width(of: " ", size: style.size) + style.tracking

        func flushLine(_ overflowed: Bool) {
            result.append(current)
            broke.append(overflowed)
            current = []
            x = 0
            pendingSpace = false
        }

        for run in runs {
            if run.text == "\n" {
                flushLine(false)
                continue
            }
            let font = font(for: run)
            let paint = paint(for: run)
            let struck = run.traits.contains(.strikethrough)
            var word = ""

            func place() {
                guard !word.isEmpty else { return }
                let wordWidth = advance(word, font)
                var gap = 0.0
                if !current.isEmpty, pendingSpace { gap = spaceWidth }
                // a lone punctuation mark hangs past the column edge rather
                // than opening a line: a line ending in `.` or `:` reads far
                // better than one beginning with it.
                let hangs = word.count == 1 && word.first.map { ".,;:!?…".contains($0) } == true
                if !current.isEmpty, !hangs, x + gap + wordWidth > width {
                    flushLine(true)
                    gap = 0
                }
                if hangs || !style.breaksLongWords || x + gap + wordWidth <= width {
                    let px = x + gap
                    current.append(Placed(
                        text: word, font: font, color: paint, x: px,
                        gapBefore: gap > 0, struck: struck))
                    x = px + wordWidth
                    pendingSpace = false
                    word = ""
                    return
                }
                // the word alone is wider than the whole line: break it into
                // chunks that fit, preferring a break after punctuation, so
                // the column grows instead of clipping.
                let characters = Array(word)
                var start = 0
                var first = true
                while start < characters.count {
                    let px = first ? x + gap : 0
                    let available = max(width - px, 1)
                    let end = chunkEnd(characters, from: start, available: available, font: font)
                    let chunk = String(characters[start ..< end])
                    let chunkWidth = advance(chunk, font)
                    current.append(Placed(
                        text: chunk, font: font, color: paint, x: px,
                        gapBefore: first && gap > 0, struck: struck))
                    x = px + chunkWidth
                    start = end
                    first = false
                    if start < characters.count { flushLine(true) }
                }
                pendingSpace = false
                word = ""
            }

            for character in run.text {
                if character == " " || character == "\t" {
                    place()
                    if !current.isEmpty { pendingSpace = true }
                } else {
                    word.append(character)
                }
            }
            place()
        }

        if !current.isEmpty {
            result.append(current)
            // the closing line was never broken by the wrap, so it is never
            // justified — it keeps the paragraph's ragged last line.
            broke.append(false)
        }
        guard style.justify else { return result }
        return justified(result, broke: broke, spaceWidth: spaceWidth, width: width)
    }

    /// open each wrap-broken line out to the measure, up to the stretch
    /// limit. a line with no open gap, or one whose residual would open the
    /// space past the limit, is returned ragged — the whole point being that
    /// a stretched line must never look worse than an uneven edge.
    private func justified(
        _ lines: [[Placed]], broke: [Bool], spaceWidth: Double, width: Double
    ) -> [[Placed]] {
        let maxExtra = spaceWidth * (max(style.justificationLimit, 1) - 1)
        var result: [[Placed]] = []
        result.reserveCapacity(lines.count)
        for (index, line) in lines.enumerated() {
            guard broke[index], !line.isEmpty else { result.append(line); continue }
            let extent = line.map { $0.x + advance($0.text, $0.font) }.max() ?? 0
            let residual = width - extent
            let gaps = line.reduce(0) { $0 + ($1.gapBefore ? 1 : 0) }
            guard gaps > 0, residual > 0.01, residual / Double(gaps) <= maxExtra else {
                result.append(line)
                continue
            }
            let share = residual / Double(gaps)
            var shift = 0.0
            result.append(line.map { placed in
                if placed.gapBefore { shift += share }
                return Placed(
                    text: placed.text, font: placed.font, color: placed.color,
                    x: placed.x + shift, gapBefore: placed.gapBefore, struck: placed.struck)
            })
        }
        return result
    }

    /// the end index of the longest run of `characters` from `start` that fits
    /// `available` points, backing up to a boundary inside the run so a long
    /// unbreakable token reads in sensible pieces rather than snapping wherever
    /// the measure happened to run out.
    ///
    /// a path or word separator is the best break and is preferred. failing one,
    /// an identifier still breaks at its own camelCase hump: `WebSocketProtocol`
    /// run out of measure reads as `WebSocket` / `Protocol`, which is legible,
    /// where `WebSocketProtoco` / `l` is not.
    private func chunkEnd(
        _ characters: [Character], from start: Int, available: Double, font: Font
    ) -> Int {
        var end = start
        var width = 0.0
        while end < characters.count {
            let characterWidth = font.width(of: String(characters[end]), size: style.size)
            if end > start, width + characterWidth > available { break }
            width += characterWidth
            end += 1
        }
        if end == start { end = start + 1 }
        guard end < characters.count else { return end }
        // a separator first, then a hump, each taking the last one in reach —
        // the longest first piece, and so the fewest pieces.
        for prefersSeparator in [true, false] {
            var boundary = start
            for index in (start + 1) ... end
                where Self.isBreak(characters, at: index, separator: prefersSeparator) {
                boundary = index
            }
            if boundary >= start + 2 { return boundary }
        }
        return end
    }

    /// whether a line may break immediately after this character.
    private static func breaksAfter(_ character: Character) -> Bool {
        switch character {
        case "/", ".", ":", ",", ";", "-", "_", ")", "(": return true
        default: return false
        }
    }

    /// whether a line may break at `index`: after a separator, or — when
    /// `separator` is false — at a camelCase hump, where an identifier's own
    /// word boundary falls.
    private static func isBreak(_ characters: [Character], at index: Int, separator: Bool) -> Bool {
        let before = characters[index - 1]
        if separator { return breaksAfter(before) }
        return before.isLowercase && characters[index].isUppercase
    }

    /// the face a run sets in.
    private func font(for run: InlineRun) -> Font {
        let bold = run.traits.contains(.bold)
        let italic = run.traits.contains(.italic)
        if run.traits.contains(.code) {
            return style.code
        }
        switch (bold, italic) {
        case (true, true): return style.boldItalic
        case (true, false): return style.bold
        case (false, true): return style.italic
        case (false, false): return style.regular
        }
    }

    /// the ink a run paints in.
    private func paint(for run: InlineRun) -> Color {
        if run.url != nil { return style.linkColor }
        if run.traits.contains(.code) { return style.codeColor }
        return style.color
    }

    // MARK: Mark

    public func write(to renderer: inout Renderer) {
        emitPlaced(
            lines(inWidth: drawWidth(renderer)),
            size: style.size, lineHeight: style.lineHeight, tracking: style.tracking,
            renderer: &renderer
        )
    }

    public func sizeThatFits(
        _ proposal: ProposedSize, in context: inout MeasureContext
    ) -> Size {
        let laid = lines(inWidth: measureWidth(proposal))
        let extent = laid.reduce(0.0) { max($0, $1.map { $0.x + advance($0.text, $0.font) }.max() ?? 0) }
        return Size(
            width: extent,
            height: Double(laid.count) * style.size * style.lineHeight
        )
    }

    /// break between laid-out lines, so a long paragraph continues on the next
    /// page instead of overflowing. every word keeps its own font and paint,
    /// because a piece carries the placed words themselves.
    public func split(
        available: Double, width: Double, in context: inout MeasureContext
    ) -> (fits: AnyMark, runover: AnyMark)? {
        let laid = lines(inWidth: width)
        let step = style.size * style.lineHeight
        guard let take = linesFitting(
            count: laid.count, available: available, lineHeight: step,
            orphans: orphans, widows: widows) else { return nil }
        return (
            AnyMark(PlacedLines(lines: Array(laid[0..<take]), size: style.size,
                                lineHeight: style.lineHeight, tracking: style.tracking, style: style)),
            AnyMark(PlacedLines(lines: Array(laid[take...]), size: style.size,
                                lineHeight: style.lineHeight, tracking: style.tracking, style: style))
        )
    }
}

// MARK: - PlacedLines

/// already-laid-out rich-text lines — the piece a `RichParagraph` split hands
/// back. it draws exactly the lines it was given, so a piece keeps every word's
/// font and colour, and it breaks again on the next page.
struct PlacedLines: Mark {
    /// the laid-out lines.
    let lines: [[RichParagraph.Placed]]
    /// the point size the lines were measured at.
    let size: Double
    /// the line advance as a multiple of `size`.
    let lineHeight: Double
    /// the tracking the run draws under; a piece must open its glyphs exactly
    /// as the run it came from did.
    var tracking: Double = 0
    /// the style the lines render under (for the split pieces to re-wrap).
    let style: RichTextStyle

    func write(to renderer: inout Renderer) {
        emitPlaced(
            lines, size: size, lineHeight: lineHeight, tracking: tracking,
            renderer: &renderer
        )
    }

    func sizeThatFits(
        _ proposal: ProposedSize, in context: inout MeasureContext
    ) -> Size {
        let extent = lines.reduce(0.0) { max($0, $1.map { $0.x + advance($0.text, $0.font) }.max() ?? 0) }
        return Size(
            width: extent,
            height: Double(lines.count) * size * lineHeight
        )
    }

    func split(
        available: Double, width: Double, in context: inout MeasureContext
    ) -> (fits: AnyMark, runover: AnyMark)? {
        let step = size * lineHeight
        guard let take = linesFitting(
            count: lines.count, available: available, lineHeight: step,
            orphans: 2, widows: 2) else { return nil }
        return (
            AnyMark(PlacedLines(lines: Array(lines[0..<take]), size: size, lineHeight: lineHeight,
                                tracking: tracking, style: style)),
            AnyMark(PlacedLines(lines: Array(lines[take...]), size: size, lineHeight: lineHeight,
                                tracking: tracking, style: style))
        )
    }

    private func advance(_ text: String, _ font: Font) -> Double {
        font.width(of: text, size: size) + tracking * Double(max(text.count - 1, 0))
    }
}

// MARK: - placed-line emission

/// where a strike rule sits in the line box, as a fraction of the type size.
/// the renderer sets a baseline at 0.80 of the box; a strike sits a quarter of
/// an em above the baseline, which is where a struck passage wants it.
public let strikeOffset = 0.55

/// the struck rule's thickness in points — the hairline the set devices are
/// drawn with.
public let strikeThickness = 0.6

/// draw one laid line with its origin at `(originX, lineTop)`: every word an
/// ordinary `Text` at its own anchor, then a rule for each struck stretch.
///
/// every consumer of laid lines draws through here — the flowing emitter and a
/// table cell alike — so a refinement to how a word is set reaches both, and a
/// run cannot be laid out one way and painted another.
public func drawPlacedLine(
    _ line: [RichParagraph.Placed],
    originX: Double,
    lineTop: Double,
    size: Double,
    tracking: Double,
    renderer: inout Renderer
) {
    for placed in line {
        Text(placed.text)
            .font(placed.font, size: size)
            .foregroundColor(placed.color)
            .at(x: originX + placed.x, y: lineTop)
            .write(to: &renderer)
    }
    for span in strikeSpans(line, size: size, tracking: tracking) {
        Rect(
            x: originX + span.start, y: lineTop + size * strikeOffset,
            width: span.end - span.start, height: strikeThickness
        )
        .fill(span.color)
        .write(to: &renderer)
    }
}

/// the stretches of one laid line that carry a strike, as `(start, end, ink)`.
///
/// consecutive struck words join into a single stretch, the word spaces
/// between them included — a rule per word leaves every space unstruck and
/// reads as a dotted line rather than a strike. a word that is not struck
/// closes the stretch, so an unstruck word in the middle of a passage breaks
/// the rule exactly where the passage does.
private func strikeSpans(
    _ line: [RichParagraph.Placed], size: Double, tracking: Double
) -> [(start: Double, end: Double, color: Color)] {
    var spans: [(start: Double, end: Double, color: Color)] = []
    var open: (start: Double, end: Double, color: Color)? = nil
    for placed in line {
        let extent = placed.x + placed.font.width(of: placed.text, size: size)
            + tracking * Double(max(placed.text.count - 1, 0))
        if placed.struck {
            if let current = open {
                open = (current.start, extent, current.color)
            } else {
                open = (placed.x, extent, placed.color)
            }
        } else if let closed = open {
            spans.append(closed)
            open = nil
        }
    }
    if let closed = open { spans.append(closed) }
    return spans
}

/// draw a laid-out line list: each word an ordinary `Text` at its own anchor,
/// under a `Tc` when the run carries tracking — so the glyphs open exactly the
/// way the wrap measured them.
private func emitPlaced(
    _ lines: [[RichParagraph.Placed]],
    size: Double,
    lineHeight: Double,
    tracking: Double,
    renderer: inout Renderer
) {
    let tracked = tracking != 0
    if tracked {
        renderer.append("q\n")
        renderer.append("\(PDFNumber(tracking)) Tc\n")
    }
    for (index, line) in lines.enumerated() {
        drawPlacedLine(
            line, originX: 0, lineTop: Double(index) * size * lineHeight,
            size: size, tracking: tracking, renderer: &renderer
        )
    }
    if tracked { renderer.append("Q\n") }
}
