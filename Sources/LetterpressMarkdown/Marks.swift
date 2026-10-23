import Letterpress

// MARK: - MarkdownTypeface

/// the three base-14 families a markdown document draws from, each with its
/// four faces selected from the bold/italic bits an inline run carries.
public enum MarkdownTypeface: String, Sendable, Hashable, CaseIterable {
    /// Helvetica.
    case sans
    /// Times.
    case serif
    /// Courier.
    case mono

    /// the font face for the given emphasis.
    public func font(bold: Bool, italic: Bool) -> Font {
        switch self {
        case .sans:
            return bold ? (italic ? .helveticaBoldOblique : .helveticaBold)
                : (italic ? .helveticaOblique : .helvetica)
        case .serif:
            return bold ? (italic ? .timesBoldItalic : .timesBold)
                : (italic ? .timesItalic : .times)
        case .mono:
            return bold ? (italic ? .courierBoldOblique : .courierBold)
                : (italic ? .courierOblique : .courier)
        }
    }
}

// MARK: - Gap

/// a blank spacer of a fixed size, used to bake markdown rhythm (space before a
/// heading, between list items, around a rule) into a block's own height.
struct Gap: Mark {
	var width: Double
	var height: Double

	init(width: Double = 0, height: Double = 0) {
		self.width = width
		self.height = height
	}

	func write(to renderer: inout Renderer) {}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		Size(width: width, height: height)
	}
}

// MARK: - TrackingModifier

/// sets pdf character spacing (`Tc`) around the wrapped text, so a small
/// uppercase label reads as set rather than typed. text state is part of the
/// graphics state, so the `q`/`Q` pair restores the previous spacing.
struct TrackingModifier: MarkModifier {
	/// the extra advance added after every character, in points.
	let amount: Double
	/// how many characters the wrapped text draws, for measurement.
	let characters: Int

	func apply<Content: Mark>(content: Content, to renderer: inout Renderer) {
		renderer.append("q\n")
		renderer.append("\(PDFNumber(amount)) Tc\n")
		content.write(to: &renderer)
		renderer.append("Q\n")
	}

	/// the wrapped text measures without tracking; add the advance `Tc` draws.
	func sizeThatFits<Content: Mark>(
		content: Content, proposal: ProposedSize, in context: inout MeasureContext
	) -> Size {
		var size = content.sizeThatFits(proposal, in: &context)
		size.width += amount * Double(max(characters - 1, 0))
		return size
	}
}

// MARK: - TrackingModifier

/// a thematic break as a set device: a hairline rule either side of a small
/// diamond in the accent ink, centred on the measure.
///
/// drawn from primitives rather than set from a glyph. the base-14 winansi set
/// carries no fleuron or asterism, so such a glyph in the source would
/// degrade to `?` — and a drawn device measures exactly and never depends on what a
/// reader happens to have installed.
struct Ornament: Mark {
	/// the width of the device itself, before it is centred.
	let span: Double
	/// the measure the device centres within.
	let columnWidth: Double
	/// the ink of the two rules.
	let ruleColor: Color
	/// the ink of the diamond.
	let accent: Color
	/// the diamond's half-diagonal, in points.
	let diamond: Double

	private var height: Double { diamond * 2 + 1 }
	private var left: Double { (columnWidth - span) / 2 }

	func write(to renderer: inout Renderer) {
		let half = span / 2
		let middle = height / 2
		let ruleLength = max(half - diamond - 4, 0)
		let ruleHeight = 0.6
		Rect(x: left, y: middle - ruleHeight / 2, width: ruleLength, height: ruleHeight)
			.fill(ruleColor)
			.write(to: &renderer)
		Rect(x: left + span - ruleLength, y: middle - ruleHeight / 2, width: ruleLength, height: ruleHeight)
			.fill(ruleColor)
			.write(to: &renderer)
		let centerX = left + half
		Polygon([
			Point(x: centerX, y: middle - diamond),
			Point(x: centerX + diamond, y: middle),
			Point(x: centerX, y: middle + diamond),
			Point(x: centerX - diamond, y: middle),
		]).fill(accent).write(to: &renderer)
	}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		Size(width: columnWidth, height: height)
	}
}

// MARK: - TitleRule

/// the device under a document title: a hairline spanning the measure, with a
/// short, heavier accent segment at its leading end.
struct TitleRule: Mark {
	/// the measure the rule spans.
	let width: Double
	/// the length of the accent segment at the leading end.
	let accentLength: Double
	/// the ink of the accent segment.
	let accent: Color
	/// the ink of the hairline.
	let hairline: Color

	private var height: Double { 1.6 }

	func write(to renderer: inout Renderer) {
		Rect(x: 0, y: 0, width: width, height: 0.6).fill(hairline).write(to: &renderer)
		Rect(x: 0, y: 0, width: min(accentLength, width), height: height).fill(accent).write(to: &renderer)
	}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		Size(width: width, height: height)
	}
}

// MARK: - CodeBlock

/// a fenced code block: a tinted panel of monospaced lines, hard-wrapped at
/// the panel width (monospace makes the character count exact).
struct CodeBlock: Mark {
	let text: String
	let width: Double
	let codeTypeface: MarkdownTypeface
	let size: Double
	let color: Color
	let background: Color
	/// the accent edge bar painted down the panel's leading side.
	let accent: Color

	private static let edgeWidth: Double = 3
	private static let insetLeft: Double = 14
	private static let insetRight: Double = 10
	private static let insetY: Double = 9
	private var lineHeight: Double { size * 1.45 }
	private var charWidth: Double { codeTypeface.font(bold: false, italic: false).width(of: "0", size: size) }
	private var charactersPerLine: Int {
		max(Int(max(width - Self.insetLeft - Self.insetRight, 1) / max(charWidth, 0.001)), 1)
	}

	/// the size `text` should set at inside a panel `width` wide: the preferred
	/// size, shrunk just enough for its longest line to fit, or the preferred
	/// size again when even `minimum` cannot hold that line — a block that has
	/// to wrap anyway loses nothing by keeping the full size.
	///
	/// without this, a line one character over the panel width becomes a full
	/// line plus an orphan fragment, and in a monospaced panel a fragment reads
	/// as a broken identifier rather than as a wrap.
	static func fittingSize(
		text: String,
		width: Double,
		preferred: Double,
		minimum: Double,
		codeTypeface: MarkdownTypeface
	) -> Double {
		let usable = max(width - insetLeft - insetRight, 1)
		let font = codeTypeface.font(bold: false, italic: false)
		let widest = text.split(separator: "\n", omittingEmptySubsequences: false)
			.map { font.width(of: String($0), size: preferred) }
			.max() ?? 0
		guard widest > usable else { return preferred }
		let scaled = preferred * (usable - 0.01) / widest
		guard scaled >= minimum else { return preferred }
		// two decimals keeps the emitted size tidy and still holds the line.
		return (scaled * 100).rounded(.down) / 100
	}

	private func wrapped() -> [String] {
		var out: [String] = []
		for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
			let string = String(line)
			if string.isEmpty {
				out.append("")
				continue
			}
			var start = string.startIndex
			while start < string.endIndex {
				let end = string.index(start, offsetBy: charactersPerLine, limitedBy: string.endIndex) ?? string.endIndex
				out.append(String(string[start ..< end]))
				start = end
			}
		}
		return out
	}

	private var height: Double {
		Self.insetY * 2 + Double(wrapped().count) * lineHeight
	}

	func write(to renderer: inout Renderer) {
		let lines = wrapped()
		let boxHeight = Self.insetY * 2 + Double(lines.count) * lineHeight
		Rect(x: 0, y: 0, width: width, height: boxHeight).fill(background).write(to: &renderer)
		Rect(x: 0, y: 0, width: Self.edgeWidth, height: boxHeight).fill(accent).write(to: &renderer)
		let font = codeTypeface.font(bold: false, italic: false)
		for (index, line) in lines.enumerated() {
			Text(line)
				.font(font, size: size)
				.foregroundColor(color)
				.at(x: Self.insetLeft, y: Self.insetY + Double(index) * lineHeight)
				.write(to: &renderer)
		}
	}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		Size(width: width, height: height)
	}

	/// break between wrapped lines, so a code block longer than a page
	/// continues instead of overflowing. each piece keeps its own tinted
	/// panel, so both read as the same block.
	func split(available: Double, width: Double, in context: inout MeasureContext) -> (fits: AnyMark, runover: AnyMark)? {
		let lines = wrapped()
		let usable = available - Self.insetY * 2
		guard usable > 0, let take = linesFitting(
			count: lines.count, available: usable, lineHeight: lineHeight,
			orphans: 1, widows: 1) else { return nil }
		return (
			AnyMark(panel(lines[0..<take])),
			AnyMark(panel(lines[take...]))
		)
	}

	private func panel(_ lines: ArraySlice<String>) -> CodeBlock {
		CodeBlock(
			text: lines.joined(separator: "\n"),
			width: width,
			codeTypeface: codeTypeface,
			size: size,
			color: color,
			background: background,
			accent: accent
		)
	}
}

// MARK: - Quote

/// a block quote: a tinted bar beside the quoted blocks.
///
/// breakable — it splits its quoted content and redraws the bar for the piece
/// that fits, so a quote longer than a page continues with its bar intact
/// instead of overflowing.
struct Quote: Mark {
	let children: [any Mark]
	let barWidth: Double
	let indent: Double
	let color: Color
	let trailing: Double

	private var body: VStack {
		VStack(alignment: .leading, spacing: 0) { children }
	}

	/// the whole quote — bar, quoted content, trailing rhythm — assembled from
	/// the pieces, so measurement and drawing agree by construction.
	private func assembled(in context: inout MeasureContext) -> any Mark {
		let extent = body.sizeThatFits(ProposedSize(width: nil, height: nil), in: &context)
		return VStack(alignment: .leading, spacing: 0) {
			HStack(alignment: .top, spacing: 0) {
				Rect(x: 0, y: 0, width: barWidth, height: extent.height).fill(color)
				Gap(width: max(indent - barWidth, 0))
				body
			}
			Gap(height: trailing)
		}
	}

	func write(to renderer: inout Renderer) {
		var context = MeasureContext(text: renderer.text)
		assembled(in: &context).write(to: &renderer)
	}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		var local = context
		let size = assembled(in: &local).sizeThatFits(proposal, in: &context)
		return size
	}

	func split(available: Double, width: Double, in context: inout MeasureContext) -> (fits: AnyMark, runover: AnyMark)? {
		let bodyWidth = max(width - indent, 1)
		guard let pieces = body.split(available: available, width: bodyWidth, in: &context) else {
			return nil
		}
		// the piece that fits keeps the bar but not the trailing rhythm (the
		// page ends there); the runover keeps both.
		return (
			AnyMark(Quote(children: [pieces.fits], barWidth: barWidth, indent: indent, color: color, trailing: 0)),
			AnyMark(Quote(children: [pieces.runover], barWidth: barWidth, indent: indent, color: color, trailing: trailing))
		)
	}
}

// the table mark moved to the core `Table` type; see `Sources/Letterpress/Table.swift`.
// the markdown layer now builds a core `Table` instead (see `MarkdownLayout.swift`).
