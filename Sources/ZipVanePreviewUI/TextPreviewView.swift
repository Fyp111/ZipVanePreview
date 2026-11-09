import ZipVaneL10n
import SwiftUI
import ZipVaneFoundation
import ZipVanePreview

/// Encoding chip + counters, shared by the text-ish renderers.
struct PreviewInfoStrip: View {
    let leading: String
    @Binding var encoding: TextEncodingOption
    var showsEncodingControl = true

    var body: some View {
        HStack(spacing: 10) {
            Text(leading)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if showsEncodingControl {
                Menu {
                    ForEach(TextEncodingOption.allCases) { option in
                        Button {
                            encoding = option
                        } label: {
                            if option == encoding {
                                Label(option.displayName, systemImage: "checkmark")
                            } else {
                                Text(option.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "character.cursor.ibeam")
                            .font(.system(size: 10))
                        Text(encoding == .automatic ? L10n.tr("自动") : encoding.displayName)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }
}

/// Monospaced rendering with an optional gutter. Used for plain text, source
/// code and restructured output (JSON / plist) alike.
///
/// `wraps` renders long lines to the available width instead of scrolling
/// horizontally (screen-width adaptation for plain-text previews); it implies
/// no gutter. `cardCorner` controls the rounded-card background: fullscreen
/// previews turn it off so text runs edge-to-edge.
struct CodeLinesView: View {
    let lines: [HighlightedLine]
    var showsLineNumbers = true
    var fontSize: CGFloat = 12
    var wraps = false
    var cardCorner = true

    private var gutterWidth: CGFloat {
        let digits = max(2, String(lines.count).count)
        return CGFloat(digits) * (fontSize * 0.62) + 10
    }

    var body: some View {
        AnchoredScrollView(wraps ? [.vertical] : [.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 8) {
                        if showsLineNumbers && !wraps {
                            Text("\(line.id + 1)")
                                .font(.system(size: fontSize - 1, design: .monospaced))
                                .foregroundStyle(Color.secondary.opacity(0.55))
                                .frame(width: gutterWidth, alignment: .trailing)
                        }
                        Text(attributed(line))
                            .font(.system(size: fontSize, design: .monospaced))
                            .fixedSize(horizontal: !wraps, vertical: false)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.vertical, 12)
            .padding(.leading, wraps ? 14 : 8)
            .padding(.trailing, wraps ? 14 : 20)
        }
        .scrollIndicators(.visible)
        .background(PreviewPalette.surface)
        .modifier(CardCorner(enabled: cardCorner))
    }

    private func attributed(_ line: HighlightedLine) -> AttributedString {
        var output = AttributedString()
        for segment in line.segments {
            var piece = AttributedString(segment.text)
            piece.foregroundColor = PreviewPalette.color(for: segment.kind)
            if segment.kind == .comment {
                piece.inlinePresentationIntent = .emphasized
            }
            output.append(piece)
        }
        return output
    }
}

/// Rounded-corner card look for embedded previews; fullscreen previews opt out.
private struct CardCorner: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            content
        }
    }
}

public struct TextPreviewView: View {
    private let document: TextDocument
    @Binding private var encoding: TextEncodingOption
    private let showsEncodingControl: Bool
    /// 全屏预览样式：无信息条、无卡片圆角、长行按屏宽换行。
    private let fullscreen: Bool
    /// 行分词在后台预计算：大文本在 body 里现算会让每次重渲染都卡主线程。
    @State private var lines: [HighlightedLine]?
    /// `lines` 是按哪段文本算出来的。切换编码后 `document.text` 变了而视图
    /// 身份没变，`lines` 会保留旧值——以前用 `lines == nil` 当守卫，于是
    /// 编码 chip 显示 GBK、正文还是旧解码。改比内容而不是比「有没有算过」。
    @State private var linesSource: String?

    public init(
        document: TextDocument,
        encoding: Binding<TextEncodingOption>,
        showsEncodingControl: Bool = true,
        fullscreen: Bool = false
    ) {
        self.document = document
        self._encoding = encoding
        self.showsEncodingControl = showsEncodingControl
        self.fullscreen = fullscreen
    }

    public var body: some View {
        VStack(spacing: 8) {
            if !fullscreen {
                PreviewInfoStrip(
                    leading: L10n.tr("%lld 行 · %@ · %@%@", document.lineCount, FileSizeFormat.text(document.byteCount), document.encodingName, document.note.map { " · " + $0 } ?? ""),
                    encoding: $encoding,
                    showsEncodingControl: showsEncodingControl
                )
            }
            if let lines {
                CodeLinesView(
                    lines: lines,
                    showsLineNumbers: !fullscreen,
                    wraps: fullscreen,
                    cardCorner: !fullscreen
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task(id: document.text) {
            let text = document.text
            guard linesSource != text else { return }
            let built = await Task.detached(priority: .userInitiated) {
                SyntaxHighlighter.plainLines(text)
            }.value
            guard !Task.isCancelled else { return }
            lines = built
            linesSource = text
        }
    }
}

public struct CodePreviewView: View {
    private let lines: [HighlightedLine]
    private let language: SourceLanguage
    private let document: TextDocument
    @Binding private var encoding: TextEncodingOption
    private let fullscreen: Bool

    public init(
        lines: [HighlightedLine],
        language: SourceLanguage,
        document: TextDocument,
        encoding: Binding<TextEncodingOption>,
        fullscreen: Bool = false
    ) {
        self.lines = lines
        self.language = language
        self.document = document
        self._encoding = encoding
        self.fullscreen = fullscreen
    }

    public var body: some View {
        VStack(spacing: 8) {
            if !fullscreen {
                PreviewInfoStrip(
                    leading: L10n.tr("%@ · %lld 行 · %@", displayLanguage, document.lineCount, FileSizeFormat.text(document.byteCount)),
                    encoding: $encoding
                )
            }
            CodeLinesView(lines: lines, cardCorner: !fullscreen)
        }
    }

    private var displayLanguage: String {
        switch language {
        case .swift: return "Swift"
        case .cLike: return L10n.tr("C 系语言")
        case .python: return "Python / Ruby"
        case .javascript: return "JavaScript / TypeScript"
        case .shell: return L10n.tr("Shell / 配置")
        case .sql: return "SQL"
        case .markup: return L10n.tr("标记语言")
        case .unknown: return L10n.tr("纯文本")
        }
    }
}

public struct StructuredPreviewView: View {
    private let text: String
    private let language: String
    private let summary: String?
    @Binding private var encoding: TextEncodingOption
    private let fullscreen: Bool
    /// 高亮在后台预计算：大 JSON 的全量高亮不该发生在每次 body 重算里。
    @State private var lines: [HighlightedLine]?
    @State private var linesSource: String?

    public init(text: String, language: String, summary: String?, encoding: Binding<TextEncodingOption>, fullscreen: Bool = false) {
        self.text = text
        self.language = language
        self.summary = summary
        self._encoding = encoding
        self.fullscreen = fullscreen
    }

    public var body: some View {
        VStack(spacing: 8) {
            if !fullscreen {
                HStack {
                    Text(language.uppercased())
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(PreviewPalette.accent.opacity(0.14), in: Capsule())
                        .foregroundStyle(PreviewPalette.accentInk)
                    if let summary {
                        Text(summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ShareLink(item: text) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            }

            if let lines {
                CodeLinesView(
                    lines: lines,
                    showsLineNumbers: true,
                    cardCorner: !fullscreen
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task(id: text) {
            // 同 `TextPreviewView`：换编码后 text 变了但视图身份没变，
            // 「算过就跳过」的守卫会把旧正文留在屏幕上。
            let source = text
            guard linesSource != source else { return }
            let target = language
            let built = await Task.detached(priority: .userInitiated) {
                SyntaxHighlighter.highlight(source, language: target == "json" ? .javascript : .unknown)
            }.value
            guard !Task.isCancelled else { return }
            lines = built
            linesSource = source
        }
    }
}
