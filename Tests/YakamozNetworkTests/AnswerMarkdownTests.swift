import MarkdownUI
import Testing
@testable import YakamozNetwork

@Suite("Answer Markdown")
struct AnswerMarkdownTests {
    private func link(_ markdown: String) -> String {
        AnswerMarkdown.linkingImages(in: markdown) { MarkdownContent($0).renderHTML() }
    }

    @Test("An image becomes a link", arguments: [
        ("![A *cat*](http://a/b.png \"t\")", "[A *cat*](http://a/b.png \"t\")"),
        ("é😀 ![one](http://a)![two](http://b).", "é😀 [one](http://a)[two](http://b)."),
        ("- > ![deep][r] ![r] ![r][]\n\n[r]: http://r", "- > [deep][r] [r] [r][]\n\n[r]: http://r"),
        ("# H ![h](http://h)\n\n| a |\n|---|\n| ![c](http://c) |", "# H [h](http://h)\n\n| a |\n|---|\n| [c](http://c) |"),
        ("**![b](http://b)** ![two\nlines](<http://a b>)", "**[b](http://b)** [two\nlines](<http://a b>)"),
        ("![](http://a) ![ ](http://b)", "[Image](http://a) [Image](http://b)"),
        ("\\\\![a](http://a)", "\\\\[a](http://a)"),
        ("[![badge](http://i \"t\")](http://h) [![](http://i)][r]\n\n[r]: http://r", "[badge](http://h) [Image][r]\n\n[r]: http://r"),
        ("[![Build status](http://i) passing](http://h)", "[Build status passing](http://h)"),
        ("[see ![a](http://i) and ![b](<http://j k> 't')](http://h) ![c](http://c)", "[see a and b](http://h) [c](http://c)"),
        ("[![b](http://i/a_(b).svg)](http://h) ![d](http://i/a_(b).svg)", "[b](http://h) [d](http://i/a_(b).svg)"),
        ("[![r]](http://h) [text] ![x \\] y](http://x)\n\n[r]: http://r", "[r](http://h) [text] [x \\] y](http://x)\n\n[r]: http://r"),
    ])
    func imagesBecomeLinks(markdown: String, expected: String) {
        #expect(link(markdown) == expected)
        #expect(!MarkdownContent(link(markdown)).renderHTML().contains("<img"))
    }

    @Test("Text that is no image stays exact", arguments: [
        "No image, but a [link](http://a) and an exclamation!",
        "`![a](http://a)` and \\![a](http://a)",
        "```\n![a](http://a)\n```\n\n    ![b](http://b)",
        "Not defined: ![a][b] and an open one: ![a](http://",
        "<div>![a](http://a)</div>",
    ])
    func otherTextIsExact(markdown: String) {
        #expect(link(markdown) == markdown)
    }

    @Test("Only the image outside the code changes")
    func mixedWithCode() {
        #expect(link("`![a](u)` ![a](http://u)\n~~~\n![a](u)\n~~~") == "`![a](u)` [a](http://u)\n~~~\n![a](u)\n~~~")
    }
}
