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

        var result = ""
        position = markdown.startIndex
        for (index, start) in candidates.enumerated() where images.contains(index) && start >= position {
            result += markdown[position ..< start]
            position = markdown.index(after: start)
            let image = markdown[position...]
            // `[alt](source)` or `[alt][ref]`, up to the end of the text of the outer link.
            let nested = #/\[([^\[\]]*)\](?:\([^()\s]*(?:\s+"[^"]*")?\)|\[[^\[\]]*\])(?=\][(\[])/#
            if result.hasSuffix("["), let badge = image.prefixMatch(of: nested) {
                result += label(badge.output.1)
                position = badge.range.upperBound
            } else if let empty = image.prefixMatch(of: /\[\s*\]/) {
                result += "[\(label(""))]"
                position = empty.range.upperBound
            }
        }
        return result + markdown[position...]
    }

    private static func label(_ alt: Substring) -> String {
        alt.allSatisfy(\.isWhitespace) ? "Image" : String(alt)
    }
}
