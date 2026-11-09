import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZipVaneFoundation
import ZipVaneL10n

public struct FileMetadata: Sendable, Hashable {
    public let url: URL
    public let name: String
    public let fileExtension: String
    public let kind: FilePreviewKind
    public let byteCount: Int64
    public let modified: Date
    public let contentType: String
    public let imagePixelSize: CGSize?
    /// 文件头判定的真实内容（`nil` = 没读，例如目录或调用方已给定 kind）。
    public let content: FileContent?
    /// 非 nil = 扩展名与内容互相矛盾，这个文件被改过名。
    public let contentConflict: FileContent?

    public var displayType: String {
        // 改名文件不按扩展名报告类型：名字已经不可信，如实说「未知」，
        // 真实内容另起一行（见 `infoItems`）。
        if contentConflict != nil { return L10n.tr("未知文件") }
        // Generic containers get misleading descriptions ("MacBinary archive"
        // for any .bin), so fall back to the sniffed kind for those.
        let vague = ["com.apple.macbinary-archive", "public.data"]
        if let type = UTType(filenameExtension: fileExtension),
           let description = type.localizedDescription,
           !vague.contains(type.identifier) {
            return description
        }
        return kind.displayName
    }

    public static func read(
        url: URL,
        kind: FilePreviewKind? = nil,
        report: FileTypeReport? = nil
    ) -> FileMetadata {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .contentTypeKey, .isDirectoryKey])
        let ext = url.pathExtension
        let isDirectory = values?.isDirectory == true
        let resolved = report ?? (isDirectory ? nil : FileTypeDetector.report(for: url))
        let detected = kind ?? (isDirectory ? .folder : (resolved?.kind ?? .unsupported))
        var pixelSize: CGSize?
        if detected == .image {
            pixelSize = Self.imageSize(url: url)
        }
        return FileMetadata(
            url: url,
            name: url.lastPathComponent,
            fileExtension: ext,
            kind: detected,
            byteCount: Int64(values?.fileSize ?? 0),
            modified: values?.contentModificationDate ?? Date(),
            contentType: values?.contentType?.identifier ?? "",
            imagePixelSize: pixelSize,
            content: resolved?.content,
            contentConflict: resolved?.conflict
        )
    }

    /// 后台读元数据：**所有读元数据的调用点都走这里**。
    ///
    /// `read(url:kind:)` 会 stat、读 512B 文件头做嗅探、图片还要 ImageIO 取尺寸，
    /// 全是磁盘 IO。iCloud 文件未下载时，这一步会等网络——留在主线程就是整个
    /// 界面卡住（首次翻页的「冻手感」就来自这里）。此前每个调用点各写一遍
    /// `Task.detached`，漏写一处就退化成同步读（`ArchiveEntryPreviewScreen` 曾
    /// 如此），所以收成一个入口。
    public static func readAsync(url: URL, kind: FilePreviewKind? = nil) async -> FileMetadata {
        await Task.detached(priority: .userInitiated) {
            read(url: url, kind: kind)
        }.value
    }

    public static func imageSize(url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double else {
            return nil
        }
        return CGSize(width: width, height: height)
    }
}
