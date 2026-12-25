import MarkdownUI
import SwiftUI
import YakamozNetwork

/// The text of an answer. While the Turn runs, it draws a few times each second at most. When
/// the Turn ends, it shows the exact text at once.
struct AnswerTextView: View {
    let text: String
    let isRunning: Bool
    @State private var streamed: StreamedText

    init(text: String, isRunning: Bool) {
        self.text = text
        self.isRunning = isRunning
        _streamed = State(initialValue: StreamedText(text))
    }

    var body: some View {
        AnswerMarkdownView(text: isRunning ? streamed.shown : text)
            .onChange(of: text) { streamed.receive(text) }
    }
}

/// Drawing the Markdown makes no network request: an answer with injected text could otherwise
/// send data of the conversation to a server in the URL of an image.
private struct AnswerMarkdownView: View {
    let text: String

    var body: some View {
        Markdown(AnswerMarkdown.linkingImages(in: text) { MarkdownContent($0).renderHTML() })
            .textSelection(.enabled)
            // The default providers fetch each URL. These see only an image that stays one.
            .markdownImageProvider(LinkedImageProvider())
            .markdownInlineImageProvider(SymbolImageProvider())
    }
}

private struct LinkedImageProvider: ImageProvider {
    @ViewBuilder
    func makeImage(url: URL?) -> some View {
        if let url { Link("Image", destination: url) } else { Text("Image") }
    }
}

private struct SymbolImageProvider: InlineImageProvider {
    func image(with _: URL, label _: String) async throws -> Image { Image(systemName: "photo") }
}
