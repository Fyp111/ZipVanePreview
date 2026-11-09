import XCTest
@testable import ZipVanePreview

final class MarkdownTests: XCTestCase {

    func testParsesHeadingsParagraphsAndRules() {
        let document = MarkdownDocument.parse("""
        # 标题

        第一段
        接续第一段

        ## 二级

        ---
        """)
        guard case let .heading(level, text) = document.blocks[0] else {
            return XCTFail("首块应为标题")
        }
        XCTAssertEqual(level, 1)
        XCTAssertEqual(text, "标题")
        guard case let .paragraph(body) = document.blocks[1] else {
            return XCTFail("第二块应为段落")
        }
        XCTAssertEqual(body, "第一段 接续第一段")
        XCTAssertTrue(document.blocks.contains { if case .divider = $0 { return true }; return false })
    }

    func testParsesFencedCodeWithLanguage() {
        let document = MarkdownDocument.parse("""
        ```swift
        let a = 1
        print(a)
        ```
        """)
        guard case let .code(language, text) = document.blocks.first else {
            return XCTFail("应为代码块")
        }
        XCTAssertEqual(language, "swift")
        XCTAssertEqual(text, "let a = 1\nprint(a)")
    }

    func testParsesListsWithDepthAndOrder() {
        let document = MarkdownDocument.parse("""
        - 第一项
          - 子项
        - 第二项

        1. 一
        2. 二
        """)
        guard case let .list(ordered, items) = document.blocks[0] else {
            return XCTFail("首块应为列表")
        }
        XCTAssertFalse(ordered)
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[1].depth, 1)

        guard case let .list(ordered2, items2) = document.blocks[1] else {
            return XCTFail("第二块应为有序列表")
        }
        XCTAssertTrue(ordered2)
        XCTAssertEqual(items2.map(\.text), ["一", "二"])
    }

    func testParsesTable() {
        let document = MarkdownDocument.parse("""
        | 名称 | 大小 |
        | --- | --- |
        | a.txt | 12 |
        | b.bin | 30 |
        """)
        guard case let .table(headers, rows) = document.blocks.first else {
            return XCTFail("应为表格")
        }
        XCTAssertEqual(headers, ["名称", "大小"])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[1], ["b.bin", "30"])
    }

    func testParsesQuote() {
        let document = MarkdownDocument.parse("> 引用内容\n> 第二行")
        guard case let .quote(text) = document.blocks.first else {
            return XCTFail("应为引用")
        }
        XCTAssertEqual(text, "引用内容\n第二行")
    }
}

final class CSVTests: XCTestCase {

    func testQuotedFieldsWithDelimitersAndNewlines() {
        let text = "name,note\n\"a,b\",\"line1\nline2\"\nplain,ok"
        let table = CSVDocument.parse(text)
        XCTAssertEqual(table.headers, ["name", "note"])
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertEqual(table.rows[0][0], "a,b")
        XCTAssertEqual(table.rows[0][1], "line1\nline2")
        XCTAssertEqual(table.rows[1][1], "ok")
    }

    func testDetectsTabDelimiter() {
        let table = CSVDocument.parse("a\tb\tc\n1\t2\t3")
        XCTAssertEqual(table.delimiter, "\t")
        XCTAssertEqual(table.columnCount, 3)
    }

    func testRowCapMarksTruncation() {
        let text = "h\n" + (1...30).map(String.init).joined(separator: "\n")
        let table = CSVDocument.parse(text, maxRows: 10)
        XCTAssertEqual(table.rows.count, 10)
        XCTAssertTrue(table.isTruncated)
        XCTAssertEqual(table.totalRowCount, 31)
    }

    func testHeaderlessModeUsesGenericColumnNames() {
        let table = CSVDocument.parse("1,2\n3,4", hasHeader: false)
        XCTAssertEqual(table.headers, ["列 1", "列 2"])
        XCTAssertEqual(table.rows.count, 2)
    }
}

final class HexDumpTests: XCTestCase {

    func testRowsAndAsciiProjection() {
        let data = Data([0x41, 0x42, 0x00, 0x7F] + Array(repeating: 0x20, count: 12) + [0x5A])
        let rows = HexDump.rows(data)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].offset, "00000000")
        XCTAssertTrue(rows[0].hex.hasPrefix("41 42 00 7F"))
        XCTAssertEqual(rows[0].ascii, "AB.." + String(repeating: " ", count: 12))
        XCTAssertEqual(rows[1].offset, "00000010")
        XCTAssertEqual(rows[1].ascii, "Z")
    }

    func testEmptyDataProducesNoRows() {
        XCTAssertTrue(HexDump.rows(Data()).isEmpty)
    }
}
