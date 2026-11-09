import XCTest
@testable import ZipVanePreview

final class FileTypeDetectorTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("zv-preview-tests", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ bytes: [UInt8]) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func testConflictingExtensionAndContentAreUnknown() throws {
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + Array(repeating: 0, count: 32)
        // `.txt` 声明文本、内容是 PNG：两边对不上就不猜，判「未知」并把真实内容带出来。
        let renamed = try write("photo.txt", png)
        XCTAssertEqual(FileTypeDetector.kind(for: renamed), .unsupported)
        XCTAssertEqual(FileTypeDetector.report(for: renamed).conflict, .image("PNG"))

        // 扩展名认不出（`.unknown`）等于没有声明，这时按内容显示。
        let unnamed = try write("photo.unknown", png)
        XCTAssertEqual(FileTypeDetector.kind(for: unnamed), .image)
        XCTAssertNil(FileTypeDetector.report(for: unnamed).conflict)
    }

    func testRenamedArchiveIsNotRenderedAsArchive() throws {
        let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04] + Array(repeating: 0, count: 28)
        // 压缩包改名 .png：图标/标签必须是「未知」，不能按 PNG 去渲染。
        let renamed = try write("photo.png", zip)
        XCTAssertEqual(FileTypeDetector.kind(for: renamed), .unsupported)
        XCTAssertEqual(FileTypeDetector.report(for: renamed).conflict, .archive(.zip))
    }

    func testZipBasedDocumentIsOfficeButPlainZipIsArchive() throws {
        let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04] + Array(repeating: 0, count: 28)
        let docx = try write("report.docx", zip)
        let archive = try write("bundle.zip", zip)
        XCTAssertEqual(FileTypeDetector.kind(for: docx), .office)
        XCTAssertEqual(FileTypeDetector.kind(for: archive), .archive)
    }

    func testMP4ContainerBrandsSeparateAudioFromVideo() throws {
        // MP4 files start with a 4-byte size field, then "ftyp", then the brand.
        func ftyp(_ brand: String) -> [UInt8] {
            [0x00, 0x00, 0x00, 0x20] + Array("ftyp".utf8) + Array(brand.utf8) + Array(repeating: 0, count: 32)
        }
        // M4A is an MP4 container, but the brand says audio.
        XCTAssertEqual(FileTypeDetector.kind(for: try write("song.mp4", ftyp("M4A "))), .audio)
        XCTAssertEqual(FileTypeDetector.kind(for: try write("song.m4a", ftyp("M4A "))), .audio)
        XCTAssertEqual(FileTypeDetector.kind(for: try write("clip.mp4", ftyp("isom"))), .video)
        XCTAssertEqual(FileTypeDetector.kind(for: try write("photo.heic", ftyp("heic"))), .image)
    }

    func testPDFAndSevenZipAndRar() throws {
        XCTAssertEqual(FileTypeDetector.kind(for: try write("a.pdf", Array("%PDF-1.7".utf8))), .pdf)
        XCTAssertEqual(FileTypeDetector.kind(for: try write("b.7z", [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])), .archive)
        XCTAssertEqual(FileTypeDetector.kind(for: try write("c.rar", Array("Rar!\u{1A}\u{07}".utf8))), .archive)
    }

    func testPlainTextAndBinaryFallback() throws {
        let text = try write("notes.unknown", Array("第一行\n第二行\n".utf8))
        XCTAssertEqual(FileTypeDetector.kind(for: text), .text)
        let binary = try write("blob.unknown", [0x00, 0x01, 0x02, 0x00, 0x03, 0x00])
        XCTAssertEqual(FileTypeDetector.kind(for: binary), .binary)
    }

    func testModernImageContainersAreRecognisedByMagic() throws {
        // WebP is a RIFF container with a WEBP brand at offset 8.
        let webp = try write("cover.bin", Array("RIFF".utf8) + [0x24, 0, 0, 0] + Array("WEBP".utf8) + [0x56, 0x50, 0x38, 0x20])
        XCTAssertEqual(FileTypeDetector.kind(for: webp), .image)
        // ICO: reserved 0, type 1, image count 1.
        let ico = try write("icon.dat", [0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x10, 0x10])
        XCTAssertEqual(FileTypeDetector.kind(for: ico), .image)
        // JPEG XL signature.
        let jxl = try write("shot.bin", [0xFF, 0x0A, 0x00, 0x00, 0x00, 0x0C, 0x4A, 0x58, 0x4C, 0x20])
        XCTAssertEqual(FileTypeDetector.kind(for: jxl), .image)
    }

    func testCompressedFramesWithoutExtensionAreStillArchives() throws {
        let zstd = try write("payload.unknown", [0x28, 0xB5, 0x2F, 0xFD, 0x00, 0x00, 0x00])
        XCTAssertEqual(FileTypeDetector.kind(for: zstd), .archive)
        let lz4 = try write("payload2.unknown", [0x04, 0x22, 0x4D, 0x18, 0x64, 0x40])
        XCTAssertEqual(FileTypeDetector.kind(for: lz4), .archive)
        XCTAssertEqual(FileTypeDetector.kind(for: try write("log.tar.zst", [0x28, 0xB5, 0x2F, 0xFD])), .archive)
    }

    /// `declaredKind` 是给视图在真判定完成前用的：只看扩展名，**不读盘**。
    /// 用一个不存在的路径也能给出答案，就是「零 IO」的证据（R13 依赖这一点）。
    func testDeclaredKindNeverTouchesDisk() {
        let missing = root.appendingPathComponent("not-created-yet.png")
        XCTAssertEqual(FileTypeDetector.declaredKind(for: missing), .image)
        XCTAssertEqual(FileTypeDetector.declaredKind(for: root.appendingPathComponent("x.unknownext")), .unsupported)
        // 名字撒谎由真判定纠正；declaredKind 只负责「先给个底色」。
        XCTAssertEqual(FileTypeDetector.declaredKind(for: root.appendingPathComponent("renameed.zip")), .archive)
    }

    /// `readAsync` 必须与同步版给出同一份结论（只是搬到了后台线程）。
    func testReadAsyncMatchesSynchronousRead() async throws {
        let url = try write("report.md", Array("# 标题\n正文".utf8))
        let sync = FileMetadata.read(url: url)
        let async = await FileMetadata.readAsync(url: url)
        XCTAssertEqual(async, sync)
        XCTAssertEqual(async.kind, .markdown)
    }
}
