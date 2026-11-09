import XCTest
@testable import ZipVanePreview

/// A provider that claims one extension, mirroring how an app teaches the
/// framework a new format.
private struct StubProvider: FilePreviewProvider {
    let identifier = "test.stub"

    func canHandle(kind: FilePreviewKind, url: URL) -> Bool {
        url.pathExtension == "stub"
    }

    func makePreview(url: URL, options: PreviewOptions) throws -> PreviewContent? {
        PreviewContent.text(TextDocument(text: "from provider", note: "插件接管"))
    }
}

final class PreviewEngineTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("zv-engine-tests", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testTextFileBecomesTextContent() throws {
        let url = try write("note.txt", "第一行\n第二行")
        let result = try PreviewEngine().load(url: url)
        XCTAssertEqual(result.kind, .text)
        guard case let .text(document) = result.content else {
            return XCTFail("应为文本内容")
        }
        XCTAssertEqual(document.lineCount, 2)
        XCTAssertEqual(result.metadata.byteCount, Int64("第一行\n第二行".utf8.count))
    }

    func testSwiftFileBecomesHighlightedCode() throws {
        let url = try write("main.swift", "func greet() -> String { \"hi\" }")
        guard case let .code(lines, language, _) = try PreviewEngine().load(url: url).content else {
            return XCTFail("应为代码内容")
        }
        XCTAssertEqual(language, .swift)
        XCTAssertTrue(lines.flatMap(\.segments).contains { $0.kind == .keyword })
    }

    func testMarkdownFileBecomesBlocks() throws {
        let url = try write("README.md", "# 标题\n\n正文")
        guard case let .markdown(document, _) = try PreviewEngine().load(url: url).content else {
            return XCTFail("应为 Markdown 内容")
        }
        XCTAssertEqual(document.blocks.count, 2)
    }

    func testCSVFileBecomesTable() throws {
        let url = try write("data.csv", "a,b\n1,2\n3,4")
        guard case let .table(table, _) = try PreviewEngine().load(url: url).content else {
            return XCTFail("应为表格内容")
        }
        XCTAssertEqual(table.headers, ["a", "b"])
        XCTAssertEqual(table.rows.count, 2)
    }

    func testJSONIsPrettyPrinted() throws {
        let url = try write("config.json", #"{"name":"ZipVane","tags":["a","b"]}"#)
        guard case let .structured(text, language, summary) = try PreviewEngine().load(url: url).content else {
            return XCTFail("应为结构化文本")
        }
        XCTAssertEqual(language, "json")
        XCTAssertTrue(text.contains("\n"))
        XCTAssertNotNil(summary)
    }

    func testProviderWinsOverBuiltIn() throws {
        let url = try write("mystery.stub", "raw")
        let engine = PreviewEngine(providers: [StubProvider()])
        guard case let .text(document) = try engine.load(url: url).content else {
            return XCTFail("插件应接管预览")
        }
        XCTAssertEqual(document.text, "from provider")
    }

    func testUnknownBinaryFallsBackToHex() throws {
        let url = root.appendingPathComponent("blob.bin")
        try Data([0x00, 0x10, 0x20, 0x30, 0x00]).write(to: url)
        guard case let .hex(rows, total) = try PreviewEngine().load(url: url).content else {
            return XCTFail("应为十六进制视图")
        }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(total, 5)
    }

    func testArchiveIsDeferredToTheApp() throws {
        let url = root.appendingPathComponent("a.zip")
        try Data([0x50, 0x4B, 0x03, 0x04] + Array(repeating: 0, count: 40)).write(to: url)
        guard case let .unsupported(message) = try PreviewEngine().load(url: url).content else {
            return XCTFail("压缩包应由宿主 App 处理")
        }
        XCTAssertTrue(message.contains("压缩包"))
    }

    func testTruncationKeepsTextReadable() throws {
        let url = try write("big.txt", String(repeating: "一行文字\n", count: 40_000))
        var options = PreviewOptions.default
        options.maxTextBytes = 4096
        guard case let .text(document) = try PreviewEngine().load(url: url, options: options).content else {
            return XCTFail("应为文本内容")
        }
        XCTAssertTrue(document.isTruncated)
        XCTAssertLessThanOrEqual(document.loadedByteCount, 4096)
        XCTAssertTrue(document.text.contains("文件较大"))
    }
}
