import Foundation
import ZipVaneL10n

/// A small RFC 4180 reader: quoted fields, embedded separators and newlines,
/// configurable delimiter detection, and a row cap for huge exports.
public struct CSVDocument: Sendable {
    public let headers: [String]
    public let rows: [[String]]
    public let columnCount: Int
    public let delimiter: Character
    public let totalRowCount: Int
    public let isTruncated: Bool

    public init(
        headers: [String],
        rows: [[String]],
        delimiter: Character,
        totalRowCount: Int,
        isTruncated: Bool
    ) {
        self.headers = headers
        self.rows = rows
        self.columnCount = max(headers.count, rows.map(\.count).max() ?? 0)
        self.delimiter = delimiter
        self.totalRowCount = totalRowCount
        self.isTruncated = isTruncated
    }

    public var delimiterName: String {
        switch delimiter {
        case "\t": return L10n.tr("制表符")
        case ";": return L10n.tr("分号")
        default: return L10n.tr("逗号")
        }
    }

    public static func detectDelimiter(_ text: String) -> Character {
        let sample = text.components(separatedBy: "\n").prefix(10).joined(separator: "\n")
        let candidates: [Character] = [",", "\t", ";"]
        var best: (Character, Int) = (",", 0)
        for candidate in candidates {
            let count = sample.reduce(into: 0) { total, character in
                if character == candidate { total += 1 }
            }
            if count > best.1 { best = (candidate, count) }
        }
        return best.0
    }

    public static func parse(
        _ text: String,
        delimiter: Character? = nil,
        maxRows: Int = 500,
        hasHeader: Bool = true
    ) -> CSVDocument {
        let separator = delimiter ?? detectDelimiter(text)
        var records: [[String]] = []
        var field = ""
        var record: [String] = []
        var inQuotes = false
        var index = text.startIndex

        func endField() {
            record.append(field)
            field = ""
        }
        func endRecord() {
            endField()
            // Drop the trailing empty line a final newline produces.
            if !(record.count == 1 && record[0].isEmpty) {
                records.append(record)
            }
            record = []
        }

        while index < text.endIndex {
            let character = text[index]
            if inQuotes {
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = text.index(after: next)
                        continue
                    }
                    inQuotes = false
                    index = text.index(after: index)
                    continue
                }
                field.append(character)
                index = text.index(after: index)
                continue
            }

            switch character {
            case "\"":
                inQuotes = true
            case separator:
                endField()
            case "\n":
                endRecord()
            case "\r":
                if text.index(after: index) < text.endIndex, text[text.index(after: index)] == "\n" {
                    index = text.index(after: index)
                }
                endRecord()
            default:
                field.append(character)
            }
            index = text.index(after: index)
        }
        if !field.isEmpty || !record.isEmpty {
            endRecord()
        }

        var headers: [String] = []
        var body = records
        if hasHeader, let first = records.first {
            headers = first
            body = Array(records.dropFirst())
        } else if let first = records.first {
            headers = (0..<first.count).map { L10n.tr("列 %lld", $0 + 1) }
        }
        let total = body.count
        let truncated = total > maxRows
        if truncated { body = Array(body.prefix(maxRows)) }
        return CSVDocument(
            headers: headers,
            rows: body,
            delimiter: separator,
            totalRowCount: total + (hasHeader ? 1 : 0),
            isTruncated: truncated
        )
    }
}
