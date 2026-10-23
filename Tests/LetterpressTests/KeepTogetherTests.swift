import LetterpressTestSupport
import Testing
@testable import Letterpress

/// a fixed-height mark so bucket arithmetic is exact.
private struct Brick: Mark {
    let height: Double

    func write(to renderer: inout Renderer) {
        renderer.append("0 0 10 \(PDFNumber(height)) re\n")
    }

    func sizeThatFits(_ proposal: ProposedSize, in context: inout MeasureContext) -> Size {
        Size(width: 10, height: height)
    }
}

/// build a galley on a 200x100 page (content box 180x80), returning the
/// rendered document and its pagination report.
private func build(@MarkBuilder content: () -> [any Mark]) -> (document: PDFDocument, warnings: [PaginationWarning]) {
    let galley = Galley(
        .custom(width: 200, height: 100),
        margins: Margins(top: 10, leading: 10, bottom: 10, trailing: 10)
    ) {
        content()
    }
    let (pages, warnings) = galley.pagination()
    return (PDFDocument { pages }, warnings)
}

/// the content stream of the 0-based physical page.
private func stream(_ document: PDFDocument, page: Int) -> String? {
    let parsed = ParsedPDF(bytes: document.render())!
    return parsed.contentStream(4 + 2 * page)
}

@Suite struct KeepTogetherTests {
    // MARK: atomic — moves whole, never splits

    @Test("a group that does not fit at the bottom of a page moves whole")
    func movesWhole() throws {
        // the 70pt brick leaves 10pt of the 80pt box; the 60pt column (four
        // 15pt lines) cannot fit there, so it moves whole to page 2.
        let (doc, warnings) = build {
            Brick(height: 70)
            KeepTogether(spacing: 0) {
                Text("l1").font(.helvetica, size: 12)
                Text("l2").font(.helvetica, size: 12)
                Text("l3").font(.helvetica, size: 12)
                Text("l4").font(.helvetica, size: 12)
            }
        }
        #expect(doc.pages.count == 2)
        #expect(warnings.isEmpty)
        let pageZero = try #require(stream(doc, page: 0))
        #expect(!pageZero.contains("(l1) Tj"))
        let pageOne = try #require(stream(doc, page: 1))
        #expect(pageOne.contains("(l1) Tj"))
        #expect(pageOne.contains("(l4) Tj"))
    }

    @Test("a group taller than the whole page overflows visibly and is reported")
    func overflowsAndIsReported() throws {
        // the column is 90pt tall; the content box is only 80pt. it takes its
        // own page, is drawn, and is reported — never dropped.
        let (doc, warnings) = build {
            KeepTogether(spacing: 0) {
                Brick(height: 90)
            }
        }
        #expect(doc.pages.count == 1)
        #expect(warnings.count == 1)
        #expect(warnings.first?.page == 1)
        #expect(warnings.first?.markIndex == 0)
        #expect(approxEqual(warnings.first?.overflow ?? -1, 10))
        #expect(try #require(stream(doc, page: 0)).contains("0 0 10 90 re"))
    }

    // MARK: measure/write agreement

    @Test("measures exactly like the equivalent vstack")
    func measuresLikeVStack() {
        let together = KeepTogether(alignment: .leading, spacing: 6) {
            Text("one").font(.helvetica, size: 12)
            Text("two").font(.helvetica, size: 12)
            Text("three").font(.helvetica, size: 12)
        }
        let stack = VStack(alignment: .leading, spacing: 6) {
            Text("one").font(.helvetica, size: 12)
            Text("two").font(.helvetica, size: 12)
            Text("three").font(.helvetica, size: 12)
        }
        #expect(sizeOf(together) == sizeOf(stack))
    }

    @Test("vstack.keepTogether wraps without changing the measured size")
    func keepTogetherExtension() {
        let stack = VStack(alignment: .center, spacing: 4) {
            Text("one").font(.helvetica, size: 12)
            Text("two").font(.helvetica, size: 12)
        }
        let together = stack.keepTogether()
        #expect(sizeOf(together) == sizeOf(stack))
    }
}

/// measure `mark` at the unconstrained proposal.
private func sizeOf(_ mark: any Mark) -> Size {
    var context = MeasureContext()
    return mark.sizeThatFits(.unconstrained, in: &context)
}

/// compare doubles within a tiny tolerance (float layout math is not
/// guaranteed binary-exact across operations).
private func approxEqual(_ a: Double, _ b: Double, tolerance: Double = 0.0005) -> Bool {
    abs(a - b) <= tolerance
}
