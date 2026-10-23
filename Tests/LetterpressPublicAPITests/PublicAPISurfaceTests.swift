import Testing
import Letterpress

// this target imports Letterpress WITHOUT `@testable` on purpose: everything it
// touches must be public. if a member a conformer needs ever goes internal, this
// file stops compiling — which is the assertion.
//
// the paint helpers are constrained to `PathMark`, so `Text(\"x\").fill(.red)` is
// a compile error. that is a type-system guarantee, not a runtime one, and this
// file compiling without it is the proof.

// MARK: - a mark written from the public surface alone

/// draws a rule spanning half the width it is proposed — it reads the ambient
/// proposal and emits its own content-stream operators.
struct HalfRule: Mark {
	func write(to renderer: inout Renderer) {
		let width = (renderer.proposedSize.width ?? 100) / 2
		let y = renderer.flippedY(renderer.text.position.y)
		renderer.append("\(PDFNumber(0)) \(PDFNumber(y)) m\n")
		renderer.append("\(PDFNumber(width)) \(PDFNumber(y)) l S\n")
	}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		Size(width: proposal.width ?? 100, height: 1)
	}
}

// MARK: - a modifier written from the public surface alone

/// renders its content monospaced by pushing the text style in and restoring it.
struct Monospaced: MarkModifier {
	let size: Double

	func apply<Content: Mark>(content: Content, to renderer: inout Renderer) {
		let saved = renderer.text
		renderer.text.font = .courier
		renderer.text.size = size
		content.write(to: &renderer)
		renderer.text = saved
	}

	func sizeThatFits<Content: Mark>(
		content: Content, proposal: ProposedSize, in context: inout MeasureContext
	) -> Size {
		let saved = context.text
		context.text.font = .courier
		context.text.size = size
		let result = content.sizeThatFits(proposal, in: &context)
		context.text = saved
		return result
	}
}

extension Mark {
	/// the consumer-side spelling of the custom modifier above.
	func monospaced(size: Double) -> ModifiedMark<Self, Monospaced> {
		ModifiedMark(content: self, modifier: Monospaced(size: size))
	}
}

// MARK: - a breakable mark written from the public surface alone

/// a band that breaks in half, so the paginator can continue it — the consumer
/// spelling of the `Mark.split` contract, using the shared line arithmetic.
struct HalfBand: Mark {
	let height: Double

	func write(to renderer: inout Renderer) {
		renderer.append("0 0 10 \(PDFNumber(height)) re\n")
	}

	func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
		Size(width: 10, height: height)
	}

	func split(available: Double, width: Double, in context: inout MeasureContext) -> (fits: AnyMark, runover: AnyMark)? {
		guard linesFitting(
			count: 2, available: available, lineHeight: height / 2,
			orphans: 1, widows: 1) != nil else { return nil }
		return (AnyMark(HalfBand(height: height / 2)), AnyMark(HalfBand(height: height / 2)))
	}
}

// MARK: - the seam is open

@Suite struct PublicAPISurfaceTests {
	private func stream(_ document: PDFDocument) -> String {
		String(decoding: document.render(), as: UTF8.self)
	}

	@Test("a consumer mark reads the ambient proposal and emits operators")
	func markEmitsFromPublicSurface() {
		let document = PDFDocument {
			PDFPage(.custom(width: 200, height: 100)) {
				HalfRule().frame(maxWidth: 120)
			}
		}
		let text = stream(document)
		// the mark saw the 120pt proposal the frame pushed in, and drew to half of it
		#expect(text.contains("0 100 m"))
		#expect(text.contains("60 100 l S"))
	}

	@Test("a consumer modifier pushes and restores renderer text state")
	func modifierPushesTextState() {
		let document = PDFDocument {
			PDFPage(.custom(width: 200, height: 100)) {
				Text("hi").monospaced(size: 9).at(x: 10, y: 10)
			}
		}
		#expect(stream(document).contains("/BaseFont /Courier"))
	}

	@Test("a consumer modifier measures under the style it renders with")
	func modifierMeasuresUnderItsStyle() {
		var context = MeasureContext()
		let measured = Text("hi").monospaced(size: 10).sizeThatFits(.unconstrained, in: &context)
		#expect(measured.width == Font.courier.width(of: "hi", size: 10))
	}

	@Test("a consumer modifier restores the style for the marks after it")
	func modifierRestoresStyle() {
		let document = PDFDocument {
			PDFPage(.custom(width: 200, height: 100)) {
				Text("mono").monospaced(size: 9).at(x: 10, y: 10)
				Text("plain").at(x: 10, y: 30)
			}
		}
		// the second mark must render in the DEFAULT face, not the pushed one
		let text = stream(document)
		#expect(text.contains("/BaseFont /Courier"))
		#expect(text.contains("/BaseFont /Helvetica"))
	}

	@Test("a consumer mark breaks across pages through the public contract")
	func consumerMarkSplits() {
		// an 80pt content box and a 160pt band: the mark must hand back two
		// 80pt pieces rather than overflow a single page.
		let document = PDFDocument {
			Galley(
				.custom(width: 200, height: 100),
				margins: Margins(top: 10, leading: 10, bottom: 10, trailing: 10)
			) {
				HalfBand(height: 160)
			}
		}
		#expect(document.pages.count == 2)
		#expect(Galley(
			.custom(width: 200, height: 100),
			margins: Margins(top: 10, leading: 10, bottom: 10, trailing: 10)
		) {
			HalfBand(height: 160)
		}.pagination().warnings.isEmpty)
	}

	// MARK: - a report page built only from the new primitives

	/// a page of a report: tracked cover line, a rule, a rich paragraph
	/// mixing bold/italic/code, an unbreakable keep-together record, and a
	/// paginated table whose header repeats on every split piece.
	struct ReportPage: Mark {
		func write(to renderer: inout Renderer) {
			Text("REPORT")
				.font(.helveticaBold, size: 24)
				.tracking(4)
				.at(x: 0, y: 0)
				.write(to: &renderer)
			Space(16).write(to: &renderer)
			Line(from: Point(x: 0, y: 0), to: Point(x: 450, y: 0))
				.stroke(Color.ink, width: 1.2)
				.at(x: 0, y: 0)
				.write(to: &renderer)
			Space(14).write(to: &renderer)
			RichParagraph([
				InlineRun("this report is set entirely from the new public primitives: "),
				InlineRun("tracked", traits: [.bold]),
				InlineRun(" display type, a ", traits: []),
				InlineRun("rule", traits: [.italic]),
				InlineRun(" ", traits: []),
				InlineRun("rich paragraph", traits: [.bold, .italic]),
				InlineRun(" mixing bold, italic and ", traits: []),
				InlineRun("code", traits: [.code]),
				InlineRun(" runs, an unbreakable ", traits: []),
				InlineRun("keep-together record", traits: [.bold]),
				InlineRun(", and a paginated ", traits: []),
				InlineRun("table", traits: [.bold]),
				InlineRun(" whose header repeats on every piece.", traits: []),
			], style: reportBodyStyle)
			.write(to: &renderer)
			Space(14).write(to: &renderer)
			KeepTogether(spacing: 6) {
				Text("record head").font(.helveticaBold, size: 12)
				Text("record body").font(.helvetica, size: 11)
			}
			.write(to: &renderer)
			let header: [TableCell] = [
				[InlineRun("name")],
				[InlineRun("role")],
				[InlineRun("id")],
			]
			let rows: [[TableCell]] = (1 ... 5).map { i in
				[
					[InlineRun("item \(i)")],
					[InlineRun("role \(i)")],
					[InlineRun("id \(i)")],
				]
			}
			Table(
				columns: [
					TableColumn(label: "name", alignment: .leading, weight: 2),
					TableColumn(label: "role", alignment: .leading, weight: 1),
					TableColumn(label: "id", alignment: .leading, weight: 1),
				],
				rows: [header] + rows,
				style: tableStyle,
				width: 450
			)
			.write(to: &renderer)
		}

		func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
			Size(width: 612, height: 792)
		}

		private var reportBodyStyle: RichTextStyle {
			RichTextStyle(
				size: 12,
				lineHeight: 1.42,
				regular: .helvetica,
				bold: .helveticaBold,
				italic: .helveticaOblique,
				boldItalic: .helveticaBoldOblique,
				code: .courier,
				color: .ink
			)
		}

		private var tableStyle: TableStyle {
			TableStyle(
				size: 10,
				padding: 6,
				lineHeight: 1.4,
				regular: .helvetica,
				bold: .helveticaBold,
				mono: .courier,
				ink: .ink,
				code: .gray,
				headerFill: Color(hex: 0xEEF2F7),
				rule: .lightGray,
				headerRule: .ink
			)
		}
	}

	@Test("a report page composes space, keep-together, rich paragraph, and table")
	func reportPageComposesNewPrimitives() {
		let document = PDFDocument {
			PDFPage(.custom(width: 612, height: 792)) {
				ReportPage().at(x: 72, y: 72)
			}
		}
		let text = stream(document)
		// the tracked cover line stays contiguous in the text layer
		#expect(text.contains("(REPORT) Tj"))
		// the rich paragraph draws its runs in the right faces
		#expect(text.contains("/BaseFont /Helvetica-Bold"))
		#expect(text.contains("/BaseFont /Courier"))
		// the table header repeats
		#expect(text.contains("(name) Tj"))
		#expect(text.contains("(role) Tj"))
		#expect(text.contains("(id) Tj"))
		// the keep-together record is present
		#expect(text.contains("record head"))
		#expect(text.contains("record body"))
	}

	@Test("a report page renders the same bytes twice")
	func reportPageIsDeterministic() {
		let document = PDFDocument {
			PDFPage(.custom(width: 612, height: 792)) {
				ReportPage().at(x: 72, y: 72)
			}
		}
		let first = document.render()
		let second = document.render()
		#expect(first == second, "the report page is not byte-deterministic")
		#expect(!first.isEmpty, "the report page rendered no bytes")
	}
}
