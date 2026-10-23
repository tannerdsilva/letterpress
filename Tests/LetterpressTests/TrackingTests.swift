import Testing
@testable import Letterpress

/// measure `mark` at the given proposal.
private func sizeOf(_ mark: any Mark, proposal: ProposedSize = .unconstrained) -> Size {
	var context = MeasureContext()
	return mark.sizeThatFits(proposal, in: &context)
}

/// compare doubles within a tiny tolerance (float layout math is not
/// guaranteed binary-exact across operations).
private func approxEqual(_ a: Double, _ b: Double, tolerance: Double = 0.0005) -> Bool {
	abs(a - b) <= tolerance
}

/// the first content stream of a one-page document built from `mark`.
private func streamOf(_ mark: any Mark) -> String {
	let doc = PDFDocument {
		PDFPage(.custom(width: 600, height: 400)) {
			mark
		}
	}
	return contentStreamText(doc)
}

// MARK: - Font.width with tracking

@Suite struct TrackingFontTests {
	@Test("tracking adds one gap per glyph pair")
	func trackingAddsGaps() {
		// "ABC": helvetica A=667, B=667, C=722 units = 20.56pt at 10pt; 3 glyphs → 2 gaps
		let untracked = Font.helvetica.width(of: "ABC", size: 10)
		let tracked = Font.helvetica.width(of: "ABC", size: 10, tracking: 2)
		#expect(approxEqual(tracked, untracked + 4.0)) // 2 gaps * 2 points
	}

	@Test("zero tracking is the identity")
	func trackingZeroIsIdentity() {
		#expect(Font.helvetica.width(of: "ABC", size: 10, tracking: 0)
			== Font.helvetica.width(of: "ABC", size: 10))
	}

	@Test("a single glyph adds no gap")
	func singleGlyphNoGap() {
		#expect(Font.helvetica.width(of: "A", size: 10, tracking: 99)
			== Font.helvetica.width(of: "A", size: 10))
	}

	@Test("an empty string stays zero")
	func emptyString() {
		#expect(Font.helvetica.width(of: "", size: 10, tracking: 99) == 0)
	}
}

// MARK: - rendering: Tc plus one Tj, and measure/render agreement

@Suite struct TrackingRenderTests {
	@Test("a tracked run emits Tc and keeps the full string in one Tj")
	func emitsTcAndOneTj() throws {
		let stream = streamOf(Text("ABC").font(.helvetica, size: 10).tracking(2))
		#expect(stream.contains("2 Tc"))
		// one Tj holding the whole run (extraction preserved)
		#expect(stream.contains("(ABC) Tj"))
		// exactly one Tc operator
		let tcLines = stream.split(separator: "\n").filter { $0 == "2 Tc" }
		#expect(tcLines.count == 1)
	}

	@Test("measure and render agree: measured width equals tracked font width")
	func measureAndRenderAgree() {
		let mark = Text("ABC").font(.helvetica, size: 10).tracking(2)
		let measured = sizeOf(mark).width
		let expected = Font.helvetica.width(of: "ABC", size: 10, tracking: 2)
		#expect(approxEqual(measured, expected, tolerance: 0.01))
	}

	@Test("identity: tracking 0 emits no Tc operator")
	func trackingZeroEmitsNothing() throws {
		let stream = streamOf(Text("ABC").font(.helvetica, size: 10).tracking(0))
		#expect(!stream.contains(" Tc"))
		#expect(stream.contains("(ABC) Tj"))
	}
}
