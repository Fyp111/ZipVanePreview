import Foundation
import ZipVaneFoundation
import ZipVaneL10n

/// A text file prepared for rendering: decoded, capped, and described.
public struct TextDocument: Sendable {
    public let text: String
    public let encodingName: String
    public let byteCount: Int64
    public let loadedByteCount: Int
    public let isTruncated: Bool
    public let lineCount: Int
    public let lineEnding: String
    /// Extra context, e.g. "从 docx 中提取的文本".
    public let note: String?

    public init(
        text: String,
        encodingName: String = "UTF-8",
        byteCount: Int64? = nil,
        loadedByteCount: Int? = nil,
        isTruncated: Bool = false,
        note: String? = nil
    ) {
        // Swift treats CRLF as a single Character, so counting `"\n"` characters
        // misses every Windows file. Detect the style first, then normalise so
        // every downstream parser only deals with LF.
        let ending: String
        if text.contains("\r\n") {
            ending = "CRLF"
        } else if text.contains("\r") {
            ending = "CR"
        } else {
            ending = "LF"
        }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        self.text = normalized
        self.encodingName = encodingName
        self.byteCount = byteCount ?? Int64(text.utf8.count)
        self.loadedByteCount = loadedByteCount ?? text.utf8.count
        self.isTruncated = isTruncated
        self.lineEnding = ending
        self.note = note

        if normalized.isEmpty {
            self.lineCount = 0
        } else {
            let components = normalized.components(separatedBy: "\n")
            self.lineCount = normalized.hasSuffix("\n") ? max(components.count - 1, 1) : components.count
        }
    }

    public static func load(
        url: URL,
        maxBytes: Int = 1_500_000,
        encoding: TextEncodingOption = .automatic
    ) throws -> TextDocument {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let total = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        var data = try handle.read(upToCount: maxBytes) ?? Data()
        let truncated = total > Int64(data.count)
        if truncated {
            // Cut on a byte-count boundary, not mid-character: multi-byte
            // encodings would otherwise decode to a trailing replacement glyph.
            data = trimTrailingBytes(data)
        }

        guard let decoded = TextDecoder.decode(data, option: encoding) else {
            throw PreviewError.undecodableText
        }
        var text = decoded.text
        if truncated { text += L10n.tr("\n\n… 文件较大，仅显示前 %lld KB", data.count / 1024) }
        return TextDocument(
            text: text,
            encodingName: decoded.encodingName,
            byteCount: total,
            loadedByteCount: data.count,
            isTruncated: truncated
        )
    }

    private static func trimTrailingBytes(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        var trimmed = 0
        while !bytes.isEmpty, trimmed < 4, bytes.last.map({ $0 & 0xC0 == 0x80 || $0 & 0x80 != 0 }) == true {
            bytes.removeLast()
            trimmed += 1
        }
        return Data(bytes)
    }

    /// Normalised lines, capped so SwiftUI never builds a 200k-row stack.
    public func lines(limit: Int = 4000) -> [String] {
        guard !text.isEmpty else { return [] }
        var result = text.components(separatedBy: "\n")
        if result.count > limit {
            result = Array(result.prefix(limit))
            result.append(L10n.tr("… 还有 %lld 行未显示", lineCount - limit))
        }
        return result
    }
}

public enum PreviewError: Error, LocalizedError, Sendable {
    case undecodableText
    case tooLarge(bytes: Int64, limit: Int64)
    case readingFailed(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .undecodableText:
            return L10n.tr("无法识别这个文件的文字编码")
        case let .tooLarge(bytes, limit):
            return L10n.tr("文件太大（%@，上限 %@）", FileSizeFormat.text(bytes), FileSizeFormat.text(limit))
        case let .readingFailed(reason):
            return reason
        case let .unsupported(reason):
            return reason
        }
    }
}

