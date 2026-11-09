import XCTest
@testable import ZipVanePreview

final class TextPipelineTests: XCTestCase {

    func testDecodesUTF8Chinese() {
        let data = Data("中文内容测试\n第二行".utf8)
        let decoded = TextDecoder.decode(data)
        XCTAssertEqual(decoded?.text, "中文内容测试\n第二行")
        XCTAssertEqual(decoded?.encodingName, "UTF-8")
    }

    func testDecodesUTF8BOMAndStripsIt() {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data("hello".utf8))
        let decoded = TextDecoder.decode(data)
        XCTAssertEqual(decoded?.text, "hello")
        XCTAssertTrue(decoded?.encodingName.contains("BOM") == true)
    }

    func testDecodesGB18030() throws {
        // "中文" encoded as GBK/GB18030.
        let bytes: [UInt8] = [0xD6, 0xD0, 0xCE, 0xC4]
        let decoded = try XCTUnwrap(TextDecoder.decode(Data(bytes)))
        XCTAssertEqual(decoded.text, "中文")
        XCTAssertTrue(decoded.encodingName.contains("GB"))
    }

    func testDecodesUTF16WithoutBOM() {
        var bytes: [UInt8] = []
        for unit in "hello".utf16 {
            bytes.append(UInt8(unit & 0xFF))
            bytes.append(UInt8(unit >> 8))
        }
        let decoded = TextDecoder.decode(Data(bytes))
        XCTAssertEqual(decoded?.text, "hello")
        XCTAssertTrue(decoded?.encodingName.contains("UTF-16") == true)
    }

    func testBinaryProbeRejectsNulBytes() {
        XCTAssertTrue(TextDecoder.looksBinary(Data([0x01, 0x00, 0x02, 0x03])))
        XCTAssertFalse(TextDecoder.looksBinary(Data("普通文本".utf8)))
    }

    func testTextDocumentCountsLinesAndDetectsCRLF() {
        let document = TextDocument(text: "a\r\nb\r\nc")
        XCTAssertEqual(document.lineCount, 3)
        XCTAssertEqual(document.lineEnding, "CRLF")
        XCTAssertEqual(document.lines().count, 3)
    }

    func testLineLimitCapsOutput() {
        let text = (1...50).map(String.init).joined(separator: "\n")
        let document = TextDocument(text: text)
        XCTAssertEqual(document.lines(limit: 10).count, 11)
        XCTAssertTrue(document.lines(limit: 10).last?.contains("未显示") == true)
    }

    func testHighlighterFindsKeywordsStringsAndComments() {
        let source = """
        // 注释
        let name = "ZipVane"
        func run() { return 42 }
        """
        let lines = SyntaxHighlighter.highlight(source, language: .swift)
        XCTAssertEqual(lines.count, 3)
        let kinds = lines.flatMap(\.segments).map(\.kind)
        XCTAssertTrue(kinds.contains(.comment))
        XCTAssertTrue(kinds.contains(.keyword))
        XCTAssertTrue(kinds.contains(.string))
        XCTAssertTrue(kinds.contains(.number))
    }

    func testHighlighterTerminatesOnUnclosedString() {
        let lines = SyntaxHighlighter.highlight("let a = \"unclosed", language: .swift)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].plainText, "let a = \"unclosed")
    }

    func testJSONPrettyPrintAndSummary() throws {
        let data = Data(#"{"a":1,"b":[1,2,3],"c":{"d":true}}"#.utf8)
        let pretty = try XCTUnwrap(StructuredText.prettyJSON(data))
        XCTAssertTrue(pretty.text.contains("\n"))
        XCTAssertEqual(pretty.summary.topLevelCount, 3)
        XCTAssertTrue(pretty.summary.isValid)
        XCTAssertGreaterThanOrEqual(pretty.summary.depth, 3)
    }

    func testPlistXMLConversion() throws {
        let plist = ["name": "ZipVane", "count": 3] as [String: Any]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let xml = try XCTUnwrap(StructuredText.propertyListXML(data))
        XCTAssertTrue(xml.contains("<key>name</key>"))
    }
}
