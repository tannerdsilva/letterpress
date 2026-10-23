# the report primitives

vertical rhythm, unbreakable records, mixed-style runs, and paginated tables —
the marks a report writer needs, all drawn through the same two-pass engine as
every other letterpress mark.

## space — a fixed vertical gap

`Space` paints nothing and occupies a fixed height. it is the primitive for
vertical rhythm between arbitrary marks in a flat galley: a rule above a
paragraph, a record above a table, a cover line above the body.

```swift
Space(16)   // sixteen points of nothing, between two marks
```

it measures as `Size(width: 0, height: max(height, 0))` — a negative height is
clamped to zero, so a negative gap never reports a negative extent. it writes no
operators at all: a `Space` is pure measurement, nothing in the content stream.

## keep together — a column that never splits

`KeepTogether` lays its children out as a column and refuses to break inside
itself. where a `VStack` splits between children, `KeepTogether` moves whole to
the next page when it does not fit, and — like any other atomic mark — overflows
visibly (reported through `PaginationWarning`) when it cannot fit even on an
empty page. it is never split and never dropped.

```swift
KeepTogether(spacing: 8) {
    Text("record head").font(.helveticaBold, size: 12)
    Text("record body").font(.helvetica, size: 11)
}
```

it measures and draws exactly like the equivalent `VStack` — `write` and
`sizeThatFits` are pure functions of the same inputs — so the paginator's
decision to move it is the same decision a measurer would make.

there is also `VStack.keepTogether()`, which wraps the stack in the same way:

```swift
VStack(spacing: 6) {
    Text("record head").font(.helveticaBold, size: 12)
    Text("record body").font(.helvetica, size: 11)
}
.keepTogether()
```

## rich paragraph — mixed-style runs that wrap and split

`RichParagraph` takes a list of `InlineRun`s and a `RichTextStyle`, wraps the
runs at the proposed width, and splits across pages by line. each run keeps its
own font and colour through the wrap, so a bold phrase mid-paragraph sets in the
bold face and a code span sets in monospace. a `\n` run forces a fresh line, and
orphans/widows keep a page break from stranding a lone line at either end.

```swift
let style = RichTextStyle(
    size: 12,
    lineHeight: 1.42,
    regular: .helvetica,
    bold: .helveticaBold,
    italic: .helveticaOblique,
    boldItalic: .helveticaBoldOblique,
    code: .courier,
    color: .ink
)

RichParagraph([
    InlineRun("this is ", traits: []),
    InlineRun("bold", traits: [.bold]),
    InlineRun(" and this is ", traits: []),
    InlineRun("`code`", traits: [.code]),
], style: style)
```

`RichTextStyle` carries the whole look in one value: size, line height, the six
faces (regular, bold, italic, bold-italic, code), the body and code colours, the
link colour, tracking, justification, and the long-word break flag. every number
is a point value, and `tracking` is folded into both the width model and the
content stream so measure and render cannot disagree.

`InlineTraits` is the option set a run selects its face from — `.bold`, `.italic`,
`.code`, `.strikethrough` — and `InlineRun` is the flat unit of text: a string,
its traits, and an optional url. the inline model is deliberately flat, so the
renderer never walks a tree to decide a font.

## table — weighted columns, rich cells, repeating header

`Table` is a paginated mark: weighted columns, cells of rich inline runs, a
header row that repeats on every split piece, and one column geometry shared by
every piece of one table. `rows[0]` is the header; the rest are body rows.

```swift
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
]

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
```

when a table is taller than the page it breaks between body rows, and the header
is redrawn on every piece. a single row taller than the remaining space is split
at a cell line boundary instead of being clipped, so a table never loses content
to one outsized row. every piece carries the whole table's column geometry, so
the columns never shuffle across a break.

`TableColumn` describes one column — its label, alignment, and relative weight.
`TableCell` is `[InlineRun]`, so a cell reuses the inline model: emphasis, code
spans, and links inside a cell parse and render the same way they do everywhere
else. `TableStyle` carries size, padding, line height, the three faces, the body
and code colours, the header fill, and the rule and header-rule colours.
