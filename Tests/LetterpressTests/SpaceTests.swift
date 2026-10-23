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

// MARK: - Space tests

@Suite struct SpaceTests {
    @Test("holds its height, occupies no width")
    func holdsHeight() {
        let space = Space(30)
        let size = sizeOf(space)
        #expect(size.width == 0)
        #expect(approxEqual(size.height, 30))
    }

    @Test("paints nothing — an empty content stream")
    func paintsNothing() throws {
        let doc = PDFDocument {
            PDFPage(.a4) {
                Space(40)
            }
        }
        let s = contentStreamText(doc)
        #expect(s.isEmpty)
    }

    @Test("inside a vstack the gap adds to the measured height")
    func addsToVStackHeight() {
        let column = VStack(spacing: 0) {
            Text("a").font(.helvetica, size: 12)
            Space(30)
            Text("b").font(.helvetica, size: 12)
        }
        // 15 + 30 + 15 = 60
        let size = sizeOf(column)
        #expect(approxEqual(size.height, 60, tolerance: 0.01))
    }

    @Test("a negative height clamps to zero")
    func clampsNegative() {
        let size = sizeOf(Space(-5))
        #expect(size == Size.zero)
    }

    @Test("space(0) paints nothing")
    func zeroPaintsNothing() throws {
        let doc = PDFDocument {
            PDFPage(.a4) {
                Space(0)
            }
        }
        let s = contentStreamText(doc)
        #expect(s.isEmpty)
    }
}
