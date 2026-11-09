import Foundation
import UniformTypeIdentifiers
import ZipVaneFoundation

/// 一次判定给出的完整结论。
///
/// `kind` 决定「怎么渲染」，`content` 是文件头里的真实归属，`conflict` 非 nil
/// 表示扩展名与内容有把握地互相矛盾（改过名的文件）。三者一起返回，是为了
/// 让「类型」「实际内容」两行信息出自同一次读盘、同一个判断。
public struct FileTypeReport: Sendable, Hashable {
    public let kind: FilePreviewKind
    public let content: FileContent
    public let conflict: FileContent?

    public var isRenamed: Bool { conflict != nil }
}

/// Sniffs a file's real type: magic bytes first, extension second. The order
/// matters — compressed containers share the same `PK\x03\x04` prefix, so the
/// extension decides between an archive and an Office document.
///
/// 唯一例外是「扩展名与内容互相矛盾」：那种文件没有可信的渲染方式，
/// 一律 `.unsupported`，由界面如实说明它是改名来的，别拿扩展名去猜。
public enum FileTypeDetector {

    /// 完整判定：内容 + 是否改名 + 渲染种类。
    public static func report(for url: URL, header: Data? = nil) -> FileTypeReport {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return FileTypeReport(kind: .folder, content: .empty, conflict: nil)
        }
        let probe = header ?? (try? readHeader(url)) ?? Data()
        return report(fileName: url.lastPathComponent, header: probe)
    }

    public static func report(fileName: String, header: Data) -> FileTypeReport {
        let content = ContentSniffer.sniff(header: header)
        let ext = (fileName as NSString).pathExtension.lowercased()
        let declared = declaredFamily(forExtension: ext)
        let verdict = ContentInspector.verdict(declared: declared, fileName: fileName, content: content)
        let conflict: FileContent? = verdict == .conflict ? content : nil
        let kind: FilePreviewKind = conflict != nil
            ? .unsupported
            : resolvedKind(extension: ext, header: header, content: content)
        return FileTypeReport(kind: kind, content: content, conflict: conflict)
    }

    /// Magic-byte verdict, independent of any file name.
    public static func magicKind(_ header: Data) -> FilePreviewKind? {
        let bytes = [UInt8](header.prefix(512))
        guard !bytes.isEmpty else { return nil }

        func has(_ signature: [UInt8], at offset: Int = 0) -> Bool {
            guard bytes.count >= offset + signature.count else { return false }
            return Array(bytes[offset..<(offset + signature.count)]) == signature
        }
        func ascii(_ text: String, at offset: Int = 0) -> Bool {
            has(Array(text.utf8), at: offset)
        }

        if has([0x89, 0x50, 0x4E, 0x47]) { return .image }                       // PNG
        if has([0xFF, 0xD8, 0xFF]) { return .image }                             // JPEG
        if ascii("GIF8") { return .image }                                       // GIF
        if ascii("BM") && bytes.count > 14 { return .image }                     // BMP
        if ascii("ftyp", at: 4) {
            let brand = String(decoding: bytes[8..<min(bytes.count, 12)], as: UTF8.self)
            if ["heic", "heix", "mif1", "msf1", "avif"].contains(brand) { return .image }
            // M4A/M4B are MP4 containers that hold audio only — the brand says so.
            if ["M4A ", "M4B ", "M4P ", "JP2 "].contains(brand) { return .audio }
            return .video
        }
        if has([0x49, 0x49, 0x2A, 0x00]) || has([0x4D, 0x4D, 0x00, 0x2A]) { return .image }  // TIFF
        if ascii("%PDF") { return .pdf }
        if ascii("ID3") { return .audio }
        if has([0xFF, 0xFB]) || has([0xFF, 0xF3]) || has([0xFF, 0xF2]) { return .audio }     // MP3
        if ascii("fLaC") { return .audio }
        if ascii("OggS") { return .audio }
        if ascii("RIFF") && ascii("WAVE", at: 8) { return .audio }
        if ascii("RIFF") && ascii("AVI", at: 8) { return .video }
        if ascii("RIFF") && ascii("WEBP", at: 8) { return .image }               // WebP
        // ICO/CUR: reserved 0, type 1 or 2, then a non-zero image count. The
        // count check keeps stray zero-filled files out of the image branch.
        if bytes.count >= 6, bytes[0] == 0, bytes[1] == 0,
           bytes[2] == 1 || bytes[2] == 2, bytes[3] == 0,
           bytes[4] != 0 || bytes[5] != 0 {
            return .image
        }
        if has([0xFF, 0x0A]) { return .image }                                   // JPEG XL
        if has([0x28, 0xB5, 0x2F, 0xFD]) { return .archive }                     // Zstandard
        if has([0x04, 0x22, 0x4D, 0x18]) { return .archive }                     // LZ4 frame
        if ascii("PK\u{03}\u{04}") || ascii("PK\u{05}\u{06}") || ascii("PK\u{07}\u{08}") {
            return .archive
        }
        if has([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) { return .archive }         // 7z
        if ascii("Rar!\u{1A}\u{07}") { return .archive }                         // RAR4
        if ascii("Rar!\u{1A}\u{07}\u{01}\u{00}") { return .archive }             // RAR5
        if has([0x1F, 0x8B]) { return .archive }                                 // GZIP
        if ascii("BZh") { return .archive }                                      // BZIP2
        if has([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) { return .archive }         // XZ
        if ascii("ustar", at: 257) { return .archive }                           // TAR
        if ascii("SQLite format 3\u{00}") { return .database }
        if ascii("OTTO") || ascii("wOFF") || ascii("wOF2") || ascii("true") { return .font }
        if ascii("bplist00") { return .propertyList }
        if ascii("// !$*UTF8*$!") { return .text }
        if has([0xCA, 0xFE, 0xBA, 0xBE]) || has([0xCF, 0xFA, 0xED, 0xFE]) { return .binary }
        if ascii("<?xml") { return .xml }
        if let first = bytes.first, first == 0x7B || first == 0x5B {              // { or [
            // A JSON document without an extension; the text pipeline confirms
            // whether it actually parses.
            return .json
        }
        return nil
    }

    /// Full detection: magic bytes, then extension, then a binary probe.
    public static func kind(for url: URL, header: Data? = nil) -> FilePreviewKind {
        report(for: url, header: header).kind
    }

    /// 只看扩展名，**不读盘**。
    ///
    /// 给 UI 在真判定（异步、要读文件头）完成前做「先用什么底色/占位符」的
    /// 决定用。`body` 里调 `kind(for:)` 是会读 512B 的磁盘 IO，每次重绘都读—— 
    /// 这类调用一律换成 `declaredKind(for:)`，真判定留给 `FileMetadata.readAsync`。
    public static func declaredKind(for url: URL) -> FilePreviewKind {
        extensionKinds[url.pathExtension.lowercased()] ?? .unsupported
    }

    /// 扩展名声明的家族。认不出的扩展名是 `.other`——没有声明就没有矛盾，
    /// 那种文件按内容来（`.bin` 里是 PNG 就按图片渲染）。
    static func declaredFamily(forExtension ext: String) -> FileFamily {
        guard let kind = extensionKinds[ext] else { return .other }
        switch kind {
        case .image: return .image
        case .audio, .video: return .media
        case .archive: return .archive
        case .font, .binary, .unsupported, .folder: return .other
        default: return .document
        }
    }

    private static func resolvedKind(
        extension extensionName: String,
        header probe: Data,
        content: FileContent
    ) -> FilePreviewKind {
        let magic = magicKind(probe)

        switch magic {
        case .archive:
            // A ZIP-based document is still an archive on the wire; the name
            // tells us which app produced it.
            if Self.officeExtensions.contains(extensionName) { return .office }
            return .archive
        case .xml:
            if extensionName == "plist" { return .propertyList }
            return .xml
        case .json:
            if extensionName == "plist" { return .propertyList }
            return .json
        case .some(let kind) where kind != .binary:
            return kind
        default:
            break
        }

        if let byExtension = Self.extensionKinds[extensionName] {
            return byExtension
        }

        if !probe.isEmpty {
            return content.family == .document ? .text : .binary
        }
        return .unsupported
    }

    public static func readHeader(_ url: URL, count: Int = 512) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: count) ?? Data()
    }

    static let officeExtensions: Set<String> = [
        "docx", "docm", "dotx", "xlsx", "xlsm", "xltx", "pptx", "pptm", "potx",
        "pages", "numbers", "key", "epub", "odt", "ods", "odp"
    ]

    static let extensionKinds: [String: FilePreviewKind] = [
        // Plain text
        "txt": .text, "text": .text, "log": .text, "rtf": .text, "srt": .text,
        "vtt": .text, "ini": .text, "cfg": .text, "conf": .text, "env": .text,
        "gitignore": .text, "license": .text, "readme": .text, "strings": .text,
        // Markdown
        "md": .markdown, "markdown": .markdown, "mdown": .markdown, "mkd": .markdown,
        // Structured text
        "json": .json, "jsonl": .json, "geojson": .json,
        "xml": .xml, "plist": .propertyList, "xib": .xml, "storyboard": .xml,
        "csv": .csv, "tsv": .csv,
        // Code
        "swift": .sourceCode, "m": .sourceCode, "mm": .sourceCode, "h": .sourceCode,
        "c": .sourceCode, "cpp": .sourceCode, "cc": .sourceCode, "hpp": .sourceCode,
        "py": .sourceCode, "rb": .sourceCode, "go": .sourceCode, "rs": .sourceCode,
        "java": .sourceCode, "kt": .sourceCode, "js": .sourceCode, "ts": .sourceCode,
        "jsx": .sourceCode, "tsx": .sourceCode, "php": .sourceCode, "cs": .sourceCode,
        "sh": .sourceCode, "bash": .sourceCode, "zsh": .sourceCode, "fish": .sourceCode,
        "sql": .sourceCode, "css": .sourceCode, "scss": .sourceCode, "less": .sourceCode,
        "html": .sourceCode, "htm": .sourceCode, "vue": .sourceCode, "svelte": .sourceCode,
        "yml": .sourceCode, "yaml": .sourceCode, "toml": .sourceCode, "dockerfile": .sourceCode,
        "makefile": .sourceCode, "gradle": .sourceCode, "lua": .sourceCode, "dart": .sourceCode,
        // Documents
        "pdf": .pdf,
        "doc": .office, "docx": .office, "xls": .office, "xlsx": .office,
        "ppt": .office, "pptx": .office, "pages": .office, "numbers": .office,
        "key": .office, "epub": .office, "odt": .office, "ods": .office, "odp": .office,
        // Media
        "png": .image, "jpg": .image, "jpeg": .image, "gif": .image, "heic": .image,
        "heif": .image, "webp": .image, "tiff": .image, "tif": .image, "bmp": .image,
        "ico": .image, "cur": .image, "jxl": .image, "avif": .image,
        "svg": .xml, "raw": .image, "psd": .image,
        "mp3": .audio, "wav": .audio, "aac": .audio, "m4a": .audio, "flac": .audio,
        "aiff": .audio, "ogg": .audio, "opus": .audio, "wma": .audio, "amr": .audio,
        "mp4": .video, "mov": .video, "m4v": .video, "mkv": .video, "avi": .video,
        "webm": .video, "flv": .video, "wmv": .video, "m2ts": .video,
        // Archives
        "zip": .archive, "7z": .archive, "rar": .archive, "tar": .archive,
        "gz": .archive, "tgz": .archive, "bz2": .archive, "tbz2": .archive,
        "xz": .archive, "txz": .archive, "zst": .archive, "tzst": .archive, "zstd": .archive,
        "lz4": .archive,
        "iso": .archive, "dmg": .archive,
        // Others
        "ttf": .font, "otf": .font, "woff": .font, "woff2": .font, "ttc": .font,
        "db": .database, "sqlite": .database, "sqlite3": .database, "realm": .database
    ]
}
