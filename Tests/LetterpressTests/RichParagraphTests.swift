import LetterpressTestSupport
import Testing
@testable import Letterpress

/// a standard serif paragraph style, mirroring the markdown body style.
private func paragraphStyle(
    size: Double = 12, orphans: Int = 2, widows: Int = 2,
    breaksLongWords: Bool = false
) -> RichTextStyle {
    RichTextStyle(
        size: size,
        lineHeight: 1.42,
        regular: .helvetica,
        bold: .helveticaBold,
        italic: .helveticaOblique,
        boldItalic: .helveticaBoldOblique,
        code: .courier,
        color: .ink,
        breaksLongWords: breaksLongWords
    )
}

private func approxEqual(_ a: Double, _ b: Double, tolerance: Double = 0.0005) -> Bool {
    abs(a - b) <= tolerance
}

/// the full rendered document as a string, so a test can assert which base
/// font names the document registered.
private func documentText(_ document: PDFDocument) -> String {
    String(decoding: document.render(), as: UTF8.self)
}

/// every `(…) Tj` payload the given page draws, concatenated, so a split test
/// can reassemble the original text from its pieces.
private func tjPayloads(_ document: PDFDocument, page: Int) -> String {
    let parsed = ParsedPDF(bytes: document.render())!
    let stream = parsed.contentStream(4 + 2 * page)!
    var result = ""
    var depth = 0
    var payload = ""
    for c in stream {
        if depth == 0 {
            if c == "(" { depth = 1; payload = "" }
            continue
        }
        if c == "(" { depth += 1; payload.append(c) }
        else if c == ")" {
            depth -= 1
            if depth == 0 { result += payload }
            else { payload.append(c) }
        } else { payload.append(c) }
    }
    return result
}

/// a galley on a narrow page so a paragraph breaks, returning the document
/// and its pagination report.
private func paginate(_ mark: Mark) -> (pages: [PDFPage], warnings: [PaginationWarning]) {
    Galley(
        .custom(width: 200, height: 100),
        margins: Margins(top: 10, leading: 10, bottom: 10, trailing: 10)
    ) {
        mark
    }
    .pagination()
}

/// the content stream of the 0-based physical page.
private func stream(_ document: PDFDocument, page: Int) -> String? {
    let parsed = ParsedPDF(bytes: document.render())
    return parsed?.contentStream(4 + 2 * page)
}

// MARK: - wrapping

@Suite struct RichParagraphWrapTests {
    @Test("a long run wraps so every line fits the measure")
    func wrapsWithinMeasure() throws {
        let runs = (1 ... 60).map { InlineRun("word\($0)") }
        let mark = RichParagraph(runs, style: paragraphStyle())
        var context = MeasureContext()
        let size = mark.sizeThatFits(
            ProposedSize(width: 200, height: nil), in: &context)
        #expect(size.height > 0)
        #expect(size.width <= 200.5)

        // render it on a narrow page so the write path is exercised too.
        let doc = PDFDocument {
            PDFPage(.custom(width: 300, height: 600)) {
                mark.at(x: 10, y: 10)
            }
        }
        let stream = contentStreamText(doc)
        #expect(stream.contains("Tj"))
    }

    @Test("a \\n run forces a fresh line")
    func newlineForcesLineBreak() {
        let runs = [
            InlineRun("first line"),
            InlineRun.lineBreak,
            InlineRun("second line"),
        ]
        let mark = RichParagraph(runs, style: paragraphStyle())
        var context = MeasureContext()
        let size = mark.sizeThatFits(
            ProposedSize(width: 500, height: nil), in: &context)
        // 12pt × 1.42 line height × 2 lines, wide enough for neither to wrap.
        #expect(approxEqual(size.height, 12 * 1.42 * 2, tolerance: 0.01))
    }

    @Test("a single word wider than the measure is cut, not overflowed")
    func cutsOverlongWord() {
        let runs = [InlineRun("abcdefghijklmnopqrstuvwxyz")]
        let mark = RichParagraph(
            runs, style: paragraphStyle(size: 10, breaksLongWords: true))
        var context = MeasureContext()
        let size = mark.sizeThatFits(
            ProposedSize(width: 30, height: nil), in: &context)
        #expect(size.width <= 30.5)
    }
}

// MARK: - style selection

@Suite struct RichParagraphStyleTests {
    @Test("a bold run names the bold font in the document")
    func boldFace() throws {
        let runs: [InlineRun] = [
            InlineRun("plain "),
            InlineRun("bold", traits: [.bold]),
        ]
        let mark = RichParagraph(runs, style: paragraphStyle())
        let doc = PDFDocument {
            PDFPage(.custom(width: 300, height: 200)) {
                mark.at(x: 10, y: 10)
            }
        }
        let text = documentText(doc)
        #expect(text.contains("/BaseFont /Helvetica-Bold"))
        #expect(text.contains("/BaseFont /Helvetica"))
    }

    @Test("a code run names courier")
    func codeFace() throws {
        let runs: [InlineRun] = [
            InlineRun("plain "),
            InlineRun("`code`", traits: [.code]),
        ]
        let mark = RichParagraph(runs, style: paragraphStyle())
        let doc = PDFDocument {
            PDFPage(.custom(width: 300, height: 200)) {
                mark.at(x: 10, y: 10)
            }
        }
        let text = documentText(doc)
        #expect(text.contains("/BaseFont /Courier"))
        #expect(text.contains("/BaseFont /Helvetica"))
    }

    @Test("bold italic names the bold-oblique face")
    func boldItalicFace() throws {
        let runs: [InlineRun] = [
            InlineRun("bi", traits: [.bold, .italic]),
        ]
        let mark = RichParagraph(runs, style: paragraphStyle())
        let doc = PDFDocument {
            PDFPage(.custom(width: 300, height: 200)) {
                mark.at(x: 10, y: 10)
            }
        }
        let text = documentText(doc)
        #expect(text.contains("/BaseFont /Helvetica-BoldOblique"))
    }
}

// MARK: - splitting

@Suite struct RichParagraphSplitTests {
    @Test("a paragraph taller than the page splits into two pieces")
    func splitsAcrossPages() throws {
        // 60 lines at 12 × 1.42 = 17.04pt each ≈ 1022pt, taller than one page.
        let runs = (1 ... 60).flatMap { [InlineRun("line\($0) "), InlineRun.lineBreak] }
        let mark = RichParagraph(runs, style: paragraphStyle())
        var context = MeasureContext()
        let full = mark.sizeThatFits(.unconstrained, in: &context)
        #expect(full.height > 841.89)

        let doc = PDFDocument {
            Galley(.custom(width: 600, height: 841.89), margins: Margins()) {
                mark
            }
        }
        #expect(doc.pages.count == 2)
        let joined = tjPayloads(doc, page: 0) + tjPayloads(doc, page: 1)
        #expect(joined.contains("line1"))
        #expect(joined.contains("line60"))
    }

    @Test("a break leaves at least `orphans` lines behind")
    func orphansRespected() throws {
        let runs = (1 ... 6).flatMap { [InlineRun("line\($0) "), InlineRun.lineBreak] }
        let mark = RichParagraph(runs, style: paragraphStyle())
        let (pages, _) = paginate(mark)
        let doc = PDFDocument { pages }
        let first = try #require(stream(doc, page: 0))
        let lineCount = first.matches(of: /line\d+/).count
        #expect(lineCount >= 2)
    }

    @Test("a break carries at least `widows` lines forward")
    func widowsRespected() throws {
        let runs = (1 ... 6).flatMap { [InlineRun("line\($0) "), InlineRun.lineBreak] }
        let mark = RichParagraph(runs, style: paragraphStyle())
        let (pages, _) = paginate(mark)
        let doc = PDFDocument { pages }
        let last = try #require(stream(doc, page: 1))
        let lineCount = last.matches(of: /line\d+/).count
        #expect(lineCount >= 2)
    }
}
