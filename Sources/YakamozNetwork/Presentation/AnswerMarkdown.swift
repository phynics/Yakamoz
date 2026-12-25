import Foundation

/// The Markdown of an answer, prepared for display.
public enum AnswerMarkdown {
    /// Turns each image into a link with the same alt text and URL, so that the user decides
    /// whether to open it. An image inside a link leaves its alt text as the text of that link.
    ///
    /// The Markdown parser of the view decides what is an image, so an image in a code block
    /// stays as it is: each `![` becomes a marker and `[`, and a real image is then a link after
    /// its marker in the HTML.
    ///
    /// - Parameter renderHTML: Parses Markdown and renders it as HTML.
    public static func linkingImages(in markdown: String, renderHTML: (String) -> String) -> String {
        // An escaped `\![` is no image.
        let candidates = markdown.ranges(of: "![").map(\.lowerBound).filter { start in
            markdown[..<start].reversed().prefix { $0 == "\\" }.count.isMultiple(of: 2)
        }
        guard !candidates.isEmpty else { return markdown }

        var marked = ""
        var position = markdown.startIndex
        for (index, start) in candidates.enumerated() {
            marked += markdown[position ..< start] + "\u{E000}\(index)\u{E001}"
            position = markdown.index(after: start)
        }
        marked += markdown[position...]
        let images = Set(renderHTML(marked).matches(of: #/\x{E000}(\d+)\x{E001}<a /#).compactMap { Int($0.output.1) })

        let spans = candidates.enumerated().compactMap { index, start in
            images.contains(index) ? ImageSpan(at: start, in: markdown) : nil
        }

        // With a marker in place of each complete image, a link around an image stays a link.
        marked = replacing(spans, in: markdown) { index, _ in "\u{E000}\(index)\u{E001}" }
        let linked = Set(renderHTML(marked).matches(of: #/<a [^>]*>(?:(?!</a>).)*/#.dotMatchesNewlines()).flatMap {
            $0.output.matches(of: #/\x{E000}(\d+)\x{E001}/#).compactMap { Int($0.output.1) }
        })
        return replacing(spans, in: markdown) { index, span in
            let alt = span.alt.allSatisfy(\.isWhitespace) ? "Image" : span.alt
            return linked.contains(index) ? String(alt) : "[\(alt)]\(span.source)"
        }
    }

    private static func replacing(
        _ spans: [ImageSpan], in markdown: String, with text: (Int, ImageSpan) -> String
    ) -> String {
        var result = ""
        var position = markdown.startIndex
        for (index, span) in spans.enumerated() where span.range.lowerBound >= position {
            result += markdown[position ..< span.range.lowerBound] + text(index, span)
            position = span.range.upperBound
        }
        return result + markdown[position...]
    }
}

/// The parts of `![alt](source)`, `![alt][source]` or `![alt]`. The caller knows that it is an image.
private struct ImageSpan {
    let range: Range<String.Index>
    let alt: Substring
    /// With its brackets, and empty for `![alt]`.
    let source: Substring

    init?(at start: String.Index, in markdown: String) {
        let open = markdown.index(after: start)
        guard let altEnd = Self.end(of: markdown[open...], open: "[", close: "]") else { return nil }
        alt = markdown[markdown.index(after: open) ..< markdown.index(before: altEnd)]
        let rest = markdown[altEnd...]
        let end = switch rest.first {
        case "(": Self.end(of: rest, open: "(", close: ")") ?? altEnd
        case "[": Self.end(of: rest, open: "[", close: "]") ?? altEnd
        default: altEnd
        }
        source = markdown[altEnd ..< end]
        range = start ..< end
    }

    /// The end of the bracket that `text` starts with. A URL in `<>` and a title in quotes can
    /// hold single brackets.
    private static func end(of text: Substring, open: Character, close: Character) -> String.Index? {
        var depth = 0
        var quote: Character?
        var previous: Character = open
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "\\" {
                index = text.index(after: index)
                if index == text.endIndex { return nil }
            } else if let closing = quote {
                if character == closing { quote = nil }
            } else if open == "(", character == "<", previous == "(" {
                quote = ">"
            } else if open == "(", character == "\"" || character == "'", previous.isWhitespace {
                quote = character
            } else if character == open {
                depth += 1
            } else if character == close {
                depth -= 1
                if depth == 0 { return text.index(after: index) }
            }
            previous = character
            index = text.index(after: index)
        }
        return nil
    }
}
