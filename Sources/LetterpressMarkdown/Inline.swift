import Letterpress

// MARK: - InlineTraits

/// the character emphasis a run carries.
///
/// an option set rather than three booleans so a run's styling is one value
/// that composes (bold+italic) and compares cleanly.
///
/// this type is defined in `Letterpress`; this alias keeps downstream
/// consumers (including `LetterpressMarkdown`'s own parser) compiling without
/// any change.
public typealias InlineTraits = Letterpress.InlineTraits

// MARK: - InlineRun

/// one horizontally-flowing run of text with the emphasis it renders under.
///
/// the inline model is deliberately flat: nesting (bold inside a link, a code
/// span inside a heading) is resolved into the trait bits at parse time, so
/// the renderer never has to walk a tree to decide a font.
///
/// this type is defined in `Letterpress`; this alias keeps downstream
/// consumers (including `LetterpressMarkdown`'s own parser) compiling without
/// any change.
public typealias InlineRun = Letterpress.InlineRun
