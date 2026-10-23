// MARK: - ReportFixtureTests

import LetterpressTestSupport
import Testing
@testable import Letterpress

// MARK: - sha256 (pure swift; the test target stays Foundation-free)

private let hexDigits = Array("0123456789abcdef")

private func hexByte(_ byte: UInt8) -> String {
    String(hexDigits[Int(byte >> 4)]) + String(hexDigits[Int(byte & 0x0F)])
}

/// the 64 round constants of sha256, in order.
private let sha256K: [UInt32] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
]

/// sha256 of `bytes`, as a lowercase hex digest. no Foundation.
private func sha256(_ bytes: [UInt8]) -> String {
    var h: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]

    // pad: a single 0x80 bit, then zeros up to 8 mod 64, then the 64-bit
    // big-endian bit length.
    var msg = bytes
    msg.append(0x80)
    while (msg.count % 64) != 56 { msg.append(0) }
    let bitLength = UInt64(bytes.count) * 8
    withUnsafePointer(to: bitLength) { ptr in
        let base = ptr.withMemoryRebound(to: UInt8.self, capacity: 8) { $0 }
        for i in 0 ..< 8 { msg.append(base[i]) }
    }

    for chunkStart in stride(from: 0, to: msg.count, by: 64) {
        var w = [UInt32](repeating: 0, count: 64)
        for i in 0 ..< 16 {
            let base = chunkStart + i * 4
            w[i] = UInt32(msg[base]) << 24
                | UInt32(msg[base + 1]) << 16
                | UInt32(msg[base + 2]) << 8
                | UInt32(msg[base + 3])
        }
        for i in 16 ..< 64 {
            let s0 = (w[i - 15] >> 7 | w[i - 15] << 25)
                ^ (w[i - 15] >> 18 | w[i - 15] << 14)
                ^ (w[i - 15] >> 3)
            let s1 = (w[i - 2] >> 17 | w[i - 2] << 15)
                ^ (w[i - 2] >> 19 | w[i - 2] << 13)
                ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }

        var a = h[0], b = h[1], c = h[2], d = h[3]
        var e = h[4], f = h[5], g = h[6], hh = h[7]
        for i in 0 ..< 64 {
            let s1 = (e >> 6 | e << 26) ^ (e >> 11 | e << 21) ^ (e >> 25 | e << 7)
            let ch = (e & f) ^ (~e & g)
            let temp1 = hh &+ s1 &+ ch &+ sha256K[i] &+ w[i]
            let s0 = (a >> 2 | a << 30) ^ (a >> 13 | a << 19) ^ (a >> 22 | a << 10)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let temp2 = s0 &+ maj
            hh = g
            g = f
            f = e
            e = d &+ temp1
            d = c
            c = b
            b = a
            a = temp1 &+ temp2
        }
        h[0] = h[0] &+ a
        h[1] = h[1] &+ b
        h[2] = h[2] &+ c
        h[3] = h[3] &+ d
        h[4] = h[4] &+ e
        h[5] = h[5] &+ f
        h[6] = h[6] &+ g
        h[7] = h[7] &+ hh
    }

    return h.map { hexByte(UInt8(($0 >> 24) & 0xFF)) + hexByte(UInt8(($0 >> 16) & 0xFF))
        + hexByte(UInt8(($0 >> 8) & 0xFF)) + hexByte(UInt8($0 & 0xFF)) }.joined()
}

// MARK: - fixture styles

/// the rich paragraph style the report body renders under.
private func reportBodyStyle() -> RichTextStyle {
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

/// the table style the report table renders under.
private func reportTableStyle() -> TableStyle {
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

/// build the report document: a tracked cover line, a rule, a rich paragraph,
/// a keep-together record, and a 25-row table that breaks across pages.
private func reportDocument() -> PDFDocument {
    let cover = Text("REPORT")
        .font(.helveticaBold, size: 24)
        .tracking(4)

    let rule = Line(from: Point(x: 0, y: 0), to: Point(x: 450, y: 0))
        .stroke(Color.ink, width: 1.2)

    let body = RichParagraph([
        InlineRun("this report is set entirely from the new public primitives: "),
        InlineRun("tracked", traits: [.bold]),
        InlineRun(" display type, a "),
        InlineRun("rule", traits: [.italic]),
        InlineRun(", a "),
        InlineRun("rich paragraph", traits: [.bold, .italic]),
        InlineRun(" mixing bold, italic and "),
        InlineRun("code", traits: [.code]),
        InlineRun(" runs, an unbreakable "),
        InlineRun("keep-together record", traits: [.bold]),
        InlineRun(", and a paginated "),
        InlineRun("table", traits: [.bold]),
        InlineRun(" whose header repeats on every piece."),
    ], style: reportBodyStyle())

    let record = KeepTogether(spacing: 6) {
        Text("record head").font(.helveticaBold, size: 12)
        Text("record body").font(.helvetica, size: 11)
    }

    let header: [TableCell] = [
        [InlineRun("name")],
        [InlineRun("role")],
        [InlineRun("id")],
    ]
    let rows: [[TableCell]] = (1 ... 25).map { i in
        [
            [InlineRun("item \(i)")],
            [InlineRun("role \(i)")],
            [InlineRun("id \(i)")],
        ]
    }
    let table = Table(
        columns: [
            TableColumn(label: "name", alignment: .leading, weight: 2),
            TableColumn(label: "role", alignment: .leading, weight: 1),
            TableColumn(label: "id", alignment: .leading, weight: 1),
        ],
        rows: [header] + rows,
        style: reportTableStyle(),
        width: 450
    )

    return PDFDocument {
        Galley(.a4, margins: .standard, spacing: 14) {
            cover
            Space(16)
            rule
            Space(14)
            body
            Space(14)
            record
            table
        }
    }
}

// MARK: - per-page content streams

/// the content stream of the 0-based physical page.
private func pageStream(_ document: PDFDocument, page: Int) -> String? {
    let parsed = ParsedPDF(bytes: document.render())!
    return parsed.contentStream(4 + 2 * page)
}

// MARK: - the suite

@Suite struct ReportFixtureTests {
    /// the rendered bytes of the fixture, so every assertion reads one build.
    private var bytes: [UInt8] { reportDocument().render() }

    @Test("the report paginates to at least two pages with no warnings")
    func paginatesWithoutWarnings() throws {
        let galley = Galley(
            .a4,
            margins: .standard,
            spacing: 14
        ) {
            Text("REPORT")
                .font(.helveticaBold, size: 24)
                .tracking(4)
            Space(16)
            Line(from: Point(x: 0, y: 0), to: Point(x: 450, y: 0))
                .stroke(Color.ink, width: 1.2)
            Space(14)
            RichParagraph([
                InlineRun("this report is set entirely from the new public primitives: "),
                InlineRun("tracked", traits: [.bold]),
                InlineRun(" and a "),
                InlineRun("rich paragraph", traits: [.bold, .italic]),
                InlineRun(" mixing bold, italic and "),
                InlineRun("code", traits: [.code]),
                InlineRun(" runs, an unbreakable "),
                InlineRun("keep-together record", traits: [.bold]),
                InlineRun(", and a paginated "),
                InlineRun("table", traits: [.bold]),
                InlineRun(" whose header repeats on every piece."),
            ], style: reportBodyStyle())
            Space(14)
            KeepTogether(spacing: 6) {
                Text("record head").font(.helveticaBold, size: 12)
                Text("record body").font(.helvetica, size: 11)
            }
            let header: [TableCell] = [
                [InlineRun("name")],
                [InlineRun("role")],
                [InlineRun("id")],
            ]
            let rows: [[TableCell]] = (1 ... 25).map { i in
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
                style: reportTableStyle(),
                width: 450
            )
        }
        let (pages, warnings) = galley.pagination()
        #expect(pages.count >= 2, "expected at least two pages, got \(pages.count)")
        #expect(warnings.isEmpty, "expected zero pagination warnings, got \(warnings.count)")
    }

    @Test("the table header repeats on every page the table spans")
    func headerRepeatsOnEveryPage() throws {
        let document = reportDocument()
        let parsed = try #require(ParsedPDF(bytes: document.render()))
        var page = 0
        while 4 + 2 * page < parsed.objectCount {
            guard let stream = parsed.contentStream(4 + 2 * page) else { break }
            #expect(stream.contains("(name) Tj"), "page \(page) lost its table header")
            page += 1
        }
        #expect(page >= 2, "expected at least two pages, got \(page)")
    }

    @Test("the tracked cover line stays one contiguous string in the text layer")
    func trackedStringIsContiguous() throws {
        let document = reportDocument()
        let stream = allContentStreams(document)
        #expect(stream.contains("(REPORT) Tj"), "the tracked cover line is not a single Tj")
        #expect(stream.contains("4 Tc"), "the tracked cover line emits its Tc")
    }

    @Test("rendering twice yields identical bytes")
    func renderingIsDeterministic() throws {
        let first = reportDocument().render()
        let second = reportDocument().render()
        #expect(first == second, "the fixture is not byte-deterministic")
        #expect(!first.isEmpty, "the fixture rendered no bytes")
    }

    @Test("the fixture's sha256 is stable")
    func fixtureHashIsStable() throws {
        let digest = sha256(bytes)
        #expect(!digest.isEmpty)
        #expect(digest.count == 64, "a sha256 digest is 64 hex digits, got \(digest.count)")
        // the recorded digest; regenerate this literal whenever the fixture's
        // composition intentionally changes, and every other change fails here.
        #expect(digest == "26e9fdf052f7c2e1602f1eeb7dcc99e3829795352b1550696a3b0abbac936fa7", "recorded digest: \(digest)")
    }
}
