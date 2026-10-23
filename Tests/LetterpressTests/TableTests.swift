@testable import Letterpress
import LetterpressTestSupport
import Testing

@Suite struct TableTests {
    private func makeStyle() -> TableStyle {
        TableStyle(
            size: 12,
            padding: 7,
            lineHeight: 1.42,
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

    private func tallTable(rowCount: Int, width: Double = 400) -> Table {
        let header: [TableCell] = [
            [InlineRun("key")],
            [InlineRun("value")],
        ]
        let rows: [[TableCell]] = [header] + (1 ... rowCount).map { i in
            [
                [InlineRun("k\(i)")],
                [InlineRun("v\(i)")],
            ]
        }
        let columns = [
            TableColumn(label: "key", alignment: .leading, weight: 1),
            TableColumn(label: "value", alignment: .leading, weight: 1),
        ]
        return Table(columns: columns, rows: rows, style: makeStyle(), width: width)
    }

    private func paginate(
        _ table: Table,
        pageSize: PageSize = .custom(width: 600, height: 400)
    ) -> (pages: [PDFPage], warnings: [PaginationWarning]) {
        Galley(pageSize, margins: Margins(top: 10, leading: 10, bottom: 10, trailing: 10)) {
            table.at(x: 0, y: 0)
        }
        .pagination()
    }

    /// the stream of one physical page, by 0-based index.
    private func pageStream(_ pages: [PDFPage], index: Int) -> String {
        let document = PDFDocument { [pages[index]] }
        return contentStreamText(document)
    }

    // MARK: header repeat

    @Test("the header repeats on every page a table spans")
    func headerRepeats() {
        let result = paginate(tallTable(rowCount: 200))
        #expect(result.pages.count > 1)
        #expect(result.warnings.isEmpty)
        for index in result.pages.indices {
            let stream = pageStream(result.pages, index: index)
            #expect(stream.contains("(key) Tj"), "page \(index) lost its header")
        }
    }

    // MARK: shared column geometry

    @Test("every piece uses the same column x-positions")
    func sharedColumnGeometry() {
        let result = paginate(tallTable(rowCount: 200))
        #expect(result.pages.count > 1)
        var firstX: Double? = nil
        for index in result.pages.indices {
            let stream = pageStream(result.pages, index: index)
            // the header's first cell is "key", drawn at columnX[0] + padding
            guard let found = xOfText("(key) Tj", in: stream) else {
                Issue.record("page \(index) lost its header cell")
                continue
            }
            if let first = firstX {
                #expect(
                    approxEqual(found, first),
                    "column origins diverged across pages: \(found) vs \(first)"
                )
            } else {
                firstX = found
            }
        }
        #expect(firstX != nil, "the header's x origin was never found")
    }

    // MARK: rows are not split across pages

    @Test("a row is never split across pages")
    func rowsNotSplit() {
        let header: [TableCell] = [[InlineRun("h1")], [InlineRun("h2")]]
        let body: [[TableCell]] = (1 ... 40).map { i in
            [[InlineRun("r\(i)a")], [InlineRun("r\(i)b")]]
        }
        let table = Table(
            columns: [
                TableColumn(label: "a", alignment: .leading),
                TableColumn(label: "b", alignment: .leading),
            ],
            rows: [header] + body,
            style: makeStyle(),
            width: 500
        )
        let result = paginate(table)
        #expect(result.pages.count > 1)
        let pageTexts = result.pages.indices.map { index -> Set<String> in
            Set(textPayloads(pageStream(result.pages, index: index)))
        }
        for i in 1 ... 40 {
            let first = "r\(i)a"
            let last = "r\(i)b"
            let pagesWithFirst = pageTexts.indices.filter { pageTexts[$0].contains(first) }
            #expect(
                pagesWithFirst.count == 1,
                "\(first) appears on \(pagesWithFirst.count) pages"
            )
            guard let page = pagesWithFirst.first else { continue }
            #expect(
                pageTexts[page].contains(last),
                "\(last) is not on the same page as \(first)"
            )
        }
    }

    // MARK: tall row

    @Test("a single row taller than the page is drawn and never dropped")
    func tallRowDrawn() {
        let long = Array(repeating: "overflowing", count: 400).joined(separator: " ")
        let table = Table(
            columns: [
                TableColumn(label: "key", alignment: .leading),
                TableColumn(label: "value", alignment: .leading),
            ],
            rows: [
                [[InlineRun("key")], [InlineRun("value")]],
                [[InlineRun(long)], [InlineRun("tail")]],
            ],
            style: makeStyle(),
            width: 400
        )
        // a page too short to hold even the header: forces the overflow path.
        let result = paginate(table, pageSize: .custom(width: 600, height: 40))
        #expect(result.pages.count >= 1)
        let joined = result.pages.indices.map {
            pageStream(result.pages, index: $0)
        }.joined()
        #expect(joined.contains("(overflowing) Tj"), "the tall row's text was dropped")
        #expect(joined.contains("(tail) Tj"), "the row's trailing cell was dropped")
        #expect(joined.contains("(key) Tj"), "the header was dropped")
    }
}

private func approxEqual(_ a: Double, _ b: Double, tolerance: Double = 0.001) -> Bool {
    abs(a - b) <= tolerance
}

/// the x-origin of the first `Tj` whose text payload is `needle` on a page stream.
private func xOfText(_ needle: String, in stream: String) -> Double? {
    let lines = stream.separated(by: "\n")
    for index in lines.indices where lines[index].hasSuffix(" Tm") {
        guard index + 1 < lines.endIndex else { continue }
        let next = lines[index + 1]
        if next == "\(needle)" {
            let parts = lines[index].separated(by: " ")
            guard parts.count == 7, parts[6] == "Tm", let x = Double(parts[4]) else { continue }
            return x
        }
    }
    return nil
}

/// the text payloads of every `Tj` on a page stream.
private func textPayloads(_ stream: String) -> [String] {
    let lines = stream.separated(by: "\n")
    var out: [String] = []
    for line in lines where line.hasSuffix(" Tj") {
        if let r = line.firstRange(of: "("), let e = line.firstRange(of: ")") {
            out.append(String(line[r.upperBound ..< e.lowerBound]))
        }
    }
    return out
}
