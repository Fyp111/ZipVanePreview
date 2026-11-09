import ZipVaneL10n
import SwiftUI
import ZipVanePreview

/// Block-level Markdown rendering. Inline emphasis is delegated to
/// `AttributedString(markdown:)` so links, bold and code spans all work.
public struct MarkdownPreviewView: View {
    private let document: MarkdownDocument
    private let textDocument: TextDocument
    @Binding private var encoding: TextEncodingOption

    public init(document: MarkdownDocument, textDocument: TextDocument, encoding: Binding<TextEncodingOption>) {
        self.document = document
        self.textDocument = textDocument
        self._encoding = encoding
    }

    public var body: some View {
        VStack(spacing: 8) {
            PreviewInfoStrip(
                leading: L10n.tr("%lld 段 · %lld 行", document.blocks.count, textDocument.lineCount),
                encoding: $encoding
            )
            AnchoredScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(document.blocks.enumerated()), id: \.offset) { _, block in
                        render(block)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .scrollIndicators(.visible)
            .background(PreviewPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    @ViewBuilder
    private func render(_ block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            Text(inline(text))
                .font(.system(size: headingSize(level), weight: .bold, design: .rounded))
                .padding(.top, level <= 2 ? 6 : 2)
                .textSelection(.enabled)

        case let .paragraph(text):
            Text(inline(text))
                .font(.system(size: 14))
                .lineSpacing(3)
                .textSelection(.enabled)

        case let .list(ordered, items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(ordered ? "\(index + 1)." : bullet(for: item.depth))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(PreviewPalette.accentInk)
                            .frame(width: 20, alignment: .trailing)
                        Text(inline(item.text))
                            .font(.system(size: 14))
                            .textSelection(.enabled)
                    }
                    .padding(.leading, CGFloat(item.depth) * 16)
                }
            }

        case let .code(language, text):
            VStack(alignment: .leading, spacing: 6) {
                if let language, !language.isEmpty {
                    Text(language)
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(PreviewPalette.accentInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(PreviewPalette.accent.opacity(0.12), in: Capsule())
                }
                ScrollView(.horizontal) {
                    Text(text)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

        case let .quote(text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(PreviewPalette.accent.opacity(0.5))
                    .frame(width: 3)
                Text(inline(text))
                    .font(.system(size: 13))
                    .italic()
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .fixedSize(horizontal: false, vertical: true)

        case let .table(headers, rows):
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    row(headers, isHeader: true)
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                        row(cells, isHeader: false)
                            .background(index.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.03))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

        case .divider:
            Divider().padding(.vertical, 2)
        }
    }

    private func row(_ cells: [String], isHeader: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                Text(inline(cell))
                    .font(.system(size: 12, weight: isHeader ? .semibold : .regular, design: .rounded))
                    .lineLimit(3)
                    .frame(minWidth: 76, maxWidth: 200, alignment: .leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
            }
        }
        .background(isHeader ? Color.primary.opacity(0.06) : Color.clear)
    }

    private func bullet(for depth: Int) -> String {
        depth == 0 ? "•" : "◦"
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 22
        case 2: return 19
        case 3: return 16.5
        default: return 15
        }
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
