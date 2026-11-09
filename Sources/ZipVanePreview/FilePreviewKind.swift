import Foundation
import ZipVaneL10n

/// What kind of preview a file deserves. Detection is byte-driven first, so a
/// `.zip` renamed to `.txt` still previews as an archive.
public enum FilePreviewKind: String, Sendable, CaseIterable, Hashable {
    case folder
    case text
    case markdown
    case sourceCode
    case json
    case xml
    case csv
    case propertyList
    case image
    case pdf
    case audio
    case video
    case office
    case archive
    case font
    case database
    case binary
    case unsupported

    public var displayName: String {
        switch self {
        case .folder: return L10n.tr("文件夹")
        case .text: return L10n.tr("文本")
        case .markdown: return "Markdown"
        case .sourceCode: return L10n.tr("代码")
        case .json: return "JSON"
        case .xml: return "XML"
        case .csv: return L10n.tr("表格")
        case .propertyList: return L10n.tr("属性列表")
        case .image: return L10n.tr("图片")
        case .pdf: return "PDF"
        case .audio: return L10n.tr("音频")
        case .video: return L10n.tr("视频")
        case .office: return L10n.tr("Office 文档")
        case .archive: return L10n.tr("压缩包")
        case .font: return L10n.tr("字体")
        case .database: return L10n.tr("数据库")
        case .binary: return L10n.tr("二进制")
        case .unsupported: return L10n.tr("未支持")
        }
    }

    public var symbolName: String {
        switch self {
        case .folder: return "folder.fill"
        case .text: return "doc.text.fill"
        case .markdown: return "text.alignleft"
        case .sourceCode: return "chevron.left.forwardslash.chevron.right"
        case .json: return "curlybraces"
        case .xml: return "chevron.left.slash.chevron.right"
        case .csv: return "tablecells"
        case .propertyList: return "list.bullet.rectangle"
        case .image: return "photo.fill"
        case .pdf: return "doc.richtext.fill"
        case .audio: return "waveform"
        case .video: return "video.fill"
        case .office: return "doc.text.below.ecg.fill"
        case .archive: return "shippingbox.fill"
        case .font: return "textformat"
        case .database: return "cylinder.split.1x2.fill"
        case .binary: return "square.grid.3x3.fill"
        case .unsupported: return "questionmark.square.dashed"
        }
    }

    /// Files these kinds are rendered from text, so the text pipeline (and the
    /// encoding switcher) applies to them.
    public var isTextual: Bool {
        switch self {
        case .text, .markdown, .sourceCode, .json, .xml, .csv, .propertyList:
            return true
        default:
            return false
        }
    }

    public var isMedia: Bool {
        switch self {
        case .image, .pdf, .audio, .video: return true
        default: return false
        }
    }
}
