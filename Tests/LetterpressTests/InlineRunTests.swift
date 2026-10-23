import Letterpress
import Testing

// MARK: - the inline model lives in core

@Suite struct InlineRunTests {
    @Test("an inline run composes traits")
    func traits() {
        let run = InlineRun("x", traits: [.bold, .italic])
        #expect(run.traits.contains(.bold))
        #expect(run.traits.contains(.italic))
    }

    @Test("traits default to empty and url defaults to nil")
    func defaults() {
        let run = InlineRun("plain")
        #expect(run.traits == [])
        #expect(run.url == nil)
    }

    @Test("a run carries its link url")
    func link() {
        let run = InlineRun("text", traits: [], url: "https://example.com")
        #expect(run.text == "text")
        #expect(run.url == "https://example.com")
    }

    @Test("lineBreak is a newline run with no traits")
    func lineBreak() {
        #expect(InlineRun.lineBreak.text == "\n")
        #expect(InlineRun.lineBreak.traits == [])
        #expect(InlineRun.lineBreak.url == nil)
    }
}
