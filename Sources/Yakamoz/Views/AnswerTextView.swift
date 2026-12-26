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
            .markdownBlockStyle(\.codeBlock) { block in
                let language = block.language ?? ""
                TranscriptOutput(title: language.isEmpty ? "Code" : language, content: block.content)
                    .markdownMargin(top: .zero, bottom: .em(1))
            }
            // The default providers fetch each URL. These see only an image that stays one.
            .markdownImageProvider(LinkedImageProvider())
            .markdownInlineImageProvider(SymbolImageProvider())
    }
}

/// Render literal text. Long lines scroll within the block and copy without wrapping.
struct TranscriptOutput: View {
    let title: String
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(content, forType: .string)
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderless)
                .controlSize(.small)
                .accessibilityLabel("Copy \(title)")
            }
            ScrollView(.horizontal) {
                Text(verbatim: content)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator.opacity(0.5)))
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
