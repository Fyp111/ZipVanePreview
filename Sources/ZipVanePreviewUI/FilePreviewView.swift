import SwiftUI
import ZipVaneL10n
import ZipVanePreview

/// One-stop preview: detect the type, decode it, and route to the right
/// renderer. Add `providers` to teach it new formats.
public struct FilePreviewView: View {

    public enum LoadState: Equatable {
        case loading
        case loaded(PreviewResult)
        case failed(String)

        public static func == (lhs: LoadState, rhs: LoadState) -> Bool {
            switch (lhs, rhs) {
            case (.loading, .loading): return true
            case let (.failed(a), .failed(b)): return a == b
            case let (.loaded(a), .loaded(b)):
                return a.metadata == b.metadata
            default: return false
            }
        }
    }

    private struct LoadKey: Hashable {
        let url: URL
        let encoding: TextEncodingOption
    }

    private let url: URL
    private let options: PreviewOptions
    private let providers: [FilePreviewProvider]
    /// 全屏沉浸样式：文本贴边换行、图片黑底通铺，交给外层自绘工具栏。
    private let fullscreen: Bool

    @State private var state: LoadState = .loading
    @State private var encoding: TextEncodingOption

    public init(
        url: URL,
        providers: [FilePreviewProvider] = [],
        options: PreviewOptions = .default,
        fullscreen: Bool = false
    ) {
        self.url = url
        self.options = options
        self.providers = providers
        self.fullscreen = fullscreen
        _encoding = State(initialValue: options.textEncoding)
    }

    public var body: some View {
        ZStack {
            switch state {
            case .loading:
                VStack(spacing: 10) {
                    ProgressView()
                    Text(L10n.tr("正在准备预览…"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            case let .failed(message):
                UnsupportedPreview(message: message, url: url)
            case let .loaded(result):
                content(result)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: LoadKey(url: url, encoding: encoding)) {
            // 缓存命中即秒出内容：惰性容器反复挂载/环回跳页的落点
            // 不再闪「正在准备预览…」。
            if let cached = PreviewResultCache.shared.lookup(url: url, encoding: encoding) {
                state = .loaded(cached)
                return
            }
            await load()
        }
    }

    @ViewBuilder
    private func content(_ result: PreviewResult) -> some View {
        switch result.content {
        case let .text(document):
            TextPreviewView(
                document: document,
                encoding: $encoding,
                showsEncodingControl: result.kind.isTextual,
                fullscreen: fullscreen
            )
        case let .code(lines, language, document):
            CodePreviewView(
                lines: lines,
                language: language,
                document: document,
                encoding: $encoding,
                fullscreen: fullscreen
            )
        case let .structured(text, language, summary):
            StructuredPreviewView(
                text: text,
                language: language,
                summary: summary,
                encoding: $encoding,
                fullscreen: fullscreen
            )
        case let .markdown(document, textDocument):
            MarkdownPreviewView(document: document, textDocument: textDocument, encoding: $encoding)
        case let .table(table, _):
            TablePreviewView(table: table)
        case let .hex(rows, total):
            HexPreviewView(rows: rows, totalBytes: total)
        case let .image(document):
            ImagePreviewView(document: document, fullscreen: fullscreen)
        case let .pdf(fileURL):
            PDFPreviewView(url: fileURL)
        case let .media(fileURL, isVideo):
            MediaPreviewView(url: fileURL, isVideo: isVideo)
        case let .unsupported(message):
            UnsupportedPreview(message: message, url: url, kind: result.kind)
        }
    }

    private func load() async {
        var request = options
        request.textEncoding = encoding
        let engine = PreviewEngine(providers: providers)
        let target = url
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try engine.load(url: target, options: request)
            }.value
            PreviewResultCache.shared.store(result, for: url, encoding: encoding)
            state = .loaded(result)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
