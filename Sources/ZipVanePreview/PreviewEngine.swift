import CoreGraphics
import Foundation
import ZipVaneL10n
import ImageIO

/// Everything a renderer needs, already decoded. Keeping this UI-free means the
/// core module can be unit tested on macOS without SwiftUI.
public enum PreviewContent: @unchecked Sendable {
    case text(TextDocument)
    case markdown(MarkdownDocument, TextDocument)
    case code(lines: [HighlightedLine], language: SourceLanguage, document: TextDocument)
    case table(CSVDocument, TextDocument)
    case structured(text: String, language: String, summary: String?)
    case hex(rows: [HexRow], totalBytes: Int64)
    case image(ImageDocument)
    case pdf(URL)
    case media(URL, isVideo: Bool)
    case unsupported(message: String)
}

public struct PreviewOptions: Sendable {
    public var maxTextBytes: Int
    public var maxHighlightBytes: Int
    public var maxCSVRows: Int
    public var maxHexBytes: Int
    public var textEncoding: TextEncodingOption
    public var maxImageBytes: Int64
    /// Long-edge cap for on-screen decoding. Bigger originals are downsampled
    /// while decoding instead of being expanded into a full-size bitmap.
    public var maxImagePixelSize: Int

    public init(
        maxTextBytes: Int = 1_500_000,
        maxHighlightBytes: Int = 600_000,
        maxCSVRows: Int = 500,
        maxHexBytes: Int = 4096,
        textEncoding: TextEncodingOption = .automatic,
        maxImageBytes: Int64 = 80 * 1024 * 1024,
        maxImagePixelSize: Int = 4096
    ) {
        self.maxTextBytes = maxTextBytes
        self.maxHighlightBytes = maxHighlightBytes
        self.maxCSVRows = maxCSVRows
        self.maxHexBytes = maxHexBytes
        self.textEncoding = textEncoding
        self.maxImageBytes = maxImageBytes
        self.maxImagePixelSize = maxImagePixelSize
    }

    public static let `default` = PreviewOptions()
}

public struct PreviewResult: Sendable {
    public let metadata: FileMetadata
    public let content: PreviewContent

    public init(metadata: FileMetadata, content: PreviewContent) {
        self.metadata = metadata
        self.content = content
    }

    public var kind: FilePreviewKind { metadata.kind }
}

/// Extension point: an app can teach the framework new formats without forking
/// it. Providers run before the built-in pipeline, and the first non-nil result
/// wins.
public protocol FilePreviewProvider: Sendable {
    var identifier: String { get }
    func canHandle(kind: FilePreviewKind, url: URL) -> Bool
    func makePreview(url: URL, options: PreviewOptions) throws -> PreviewContent?
}

/// Decides how a file should be shown and produces the render-ready content.
public final class PreviewEngine: @unchecked Sendable {

    private let providers: [FilePreviewProvider]

    public init(providers: [FilePreviewProvider] = []) {
        self.providers = providers
    }

    public func load(url: URL, options: PreviewOptions = .default) throws -> PreviewResult {
        let report = FileTypeDetector.report(for: url)
        let kind = report.kind
        let metadata = FileMetadata.read(url: url, kind: kind, report: report)

        // 改名文件：名字与内容各说一套，两种渲染方式都会误导。
        // 一句话说死，具体「它其实是 PNG」放在信息面板的「实际内容」里。
        if report.conflict != nil {
            return PreviewResult(
                metadata: metadata,
                content: .unsupported(message: L10n.tr("文件已损坏或扩展名错误"))
            )
        }

        for provider in providers where provider.canHandle(kind: kind, url: url) {
            if let content = try provider.makePreview(url: url, options: options) {
                return PreviewResult(metadata: metadata, content: content)
            }
        }

        let content = try builtInContent(url: url, kind: kind, metadata: metadata, options: options)
        return PreviewResult(metadata: metadata, content: content)
    }

    private func builtInContent(
        url: URL,
        kind: FilePreviewKind,
        metadata: FileMetadata,
        options: PreviewOptions
    ) throws -> PreviewContent {
        switch kind {
        case .folder:
            return .unsupported(message: L10n.tr("文件夹请直接进入浏览"))

        case .text, .sourceCode, .xml, .propertyList, .json:
            let document = try TextDocument.load(url: url, maxBytes: options.maxTextBytes, encoding: options.textEncoding)
            switch kind {
            case .json:
                let data = try readLimited(url, limit: options.maxTextBytes)
                if let pretty = StructuredText.prettyJSON(data) {
                    let summary = L10n.tr("%lld 个节点 · 深度 %lld", pretty.summary.nodeCount, pretty.summary.depth)
                    return .structured(text: pretty.text, language: "json", summary: summary)
                }
                return .text(document)
            case .propertyList:
                let data = try readLimited(url, limit: options.maxTextBytes)
                if let xml = StructuredText.propertyListXML(data) {
                    return .structured(text: xml, language: "xml", summary: L10n.tr("属性列表"))
                }
                return .text(document)
            case .sourceCode:
                let language = SourceLanguage.detect(fromExtension: url.pathExtension)
                if dataLength(document) <= options.maxHighlightBytes {
                    let lines = SyntaxHighlighter.highlight(document.text, language: language)
                    return .code(lines: lines, language: language, document: document)
                }
                return .text(document)
            default:
                return .text(document)
            }

        case .markdown:
            let document = try TextDocument.load(url: url, maxBytes: options.maxTextBytes, encoding: options.textEncoding)
            return .markdown(MarkdownDocument.parse(document.text), document)

        case .csv:
            let document = try TextDocument.load(url: url, maxBytes: options.maxTextBytes, encoding: options.textEncoding)
            let table = CSVDocument.parse(document.text, maxRows: options.maxCSVRows)
            return .table(table, document)

        case .image:
            guard metadata.byteCount <= options.maxImageBytes else {
                throw PreviewError.tooLarge(bytes: metadata.byteCount, limit: options.maxImageBytes)
            }
            let document = try ImageDocument.load(url: url, maxPixelSize: options.maxImagePixelSize)
            return .image(document)

        case .pdf:
            return .pdf(url)

        case .audio:
            return .media(url, isVideo: false)

        case .video:
            return .media(url, isVideo: true)

        case .archive:
            return .unsupported(message: L10n.tr("这是压缩包，请在 ZipVane 中打开查看目录并解压"))

        case .office:
            return .unsupported(message: L10n.tr("该文档格式需要第三方渲染器；可先用系统「快速查看」打开"))

        case .font:
            return .unsupported(message: L10n.tr("字体文件暂不支持预览"))

        case .database:
            return .unsupported(message: L10n.tr("数据库文件暂不支持预览"))

        case .binary:
            let dump = try HexDump.rows(url: url, limit: options.maxHexBytes)
            return .hex(rows: dump.rows, totalBytes: dump.total)

        case .unsupported:
            if let dump = try? HexDump.rows(url: url, limit: options.maxHexBytes) {
                return .hex(rows: dump.rows, totalBytes: dump.total)
            }
            return .unsupported(message: L10n.tr("无法识别这个文件的类型"))
        }
    }

    private func readLimited(_ url: URL, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: limit) ?? Data()
    }

    private func dataLength(_ document: TextDocument) -> Int {
        document.loadedByteCount
    }
}
