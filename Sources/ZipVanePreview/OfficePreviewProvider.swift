import Foundation
import ZipVaneCore
import ZipVaneL10n

/// Teaches the preview framework to read Office and EPUB containers. These are
/// ZIP files, so the existing archive engine does the container work and only
/// the XML-to-text step is new.
///
/// 归属说明：这是纯内容提取逻辑（解析容器 → 抽文本 → 出 `TextDocument`），
/// 与任何 SwiftUI 视图无关，因此放在预览引擎包内，而不是某个 View 文件里。
public struct OfficePreviewProvider: FilePreviewProvider {

    public let identifier = "zipvane.office"

    public init() {}

    public func canHandle(kind: FilePreviewKind, url: URL) -> Bool {
        kind == .office
    }

    public func makePreview(url: URL, options: PreviewOptions) throws -> PreviewContent? {
        let ext = url.pathExtension.lowercased()
        guard let archive = try? Archive(url: url) else { return nil }
        let targets = entryPaths(for: ext, in: archive)
        guard !targets.isEmpty else { return nil }

        var sections: [String] = []
        var extractedAny = false
        for path in targets {
            guard let entry = archive.entries.first(where: { $0.path == path }) else { continue }
            guard let temporary = try? archive.exportToTemporaryFile(entry: entry) else { continue }
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard let data = try? Data(contentsOf: temporary), data.count <= 8 * 1024 * 1024 else { continue }
            let text = Self.plainText(fromXML: data)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            extractedAny = true
            sections.append(text)
        }
        guard extractedAny else { return nil }

        let document = TextDocument(
            text: sections.joined(separator: "\n\n"),
            encodingName: "UTF-8",
            note: L10n.tr("从 %@ 提取的文本", ext.uppercased())
        )
        return .text(document)
    }

    private func entryPaths(for ext: String, in archive: Archive) -> [String] {
        switch ext {
        case "docx", "docm", "dotx", "odt":
            return ["word/document.xml", "content.xml"]
        case "pptx", "pptm", "potx", "odp":
            return archive.entries
                .filter { $0.path.hasPrefix("ppt/slides/slide") && $0.path.hasSuffix(".xml") }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                .map(\.path)
        case "xlsx", "xlsm", "xltx", "ods":
            return ["xl/sharedStrings.xml", "content.xml"]
        case "epub":
            return archive.entries
                .filter { $0.path.hasSuffix(".xhtml") || $0.path.hasSuffix(".html") }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                .prefix(3)
                .map(\.path)
        default:
            return []
        }
    }

    /// Office XML is mostly markup; keeping the paragraph boundaries is enough
    /// to read (and copy) the document body.
    static func plainText(fromXML data: Data) -> String {
        guard var xml = String(data: data, encoding: .utf8) else { return "" }
        let replacements: [(String, String)] = [
            ("</w:p>", "\n"),
            ("</a:p>", "\n"),
            ("</si>", "\n"),
            ("<w:br/>", "\n"),
            ("<w:tab/>", "\t"),
            ("</td>", "\t"),
            ("</tr>", "\n"),
            ("</w:tr>", "\n"),
            ("</text:p>", "\n"),
            ("</text:h>", "\n")
        ]
        for (needle, replacement) in replacements {
            xml = xml.replacingOccurrences(of: needle, with: replacement)
        }
        xml = xml.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&#10;", "\n")
        ]
        for (needle, replacement) in entities {
            xml = xml.replacingOccurrences(of: needle, with: replacement)
        }
        // Collapse the runs of blank lines the tag removal leaves behind.
        xml = xml.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return xml
    }
}
