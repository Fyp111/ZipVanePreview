import Foundation

public struct MarkdownListItem: Sendable, Equatable, Hashable {
    public let depth: Int
    public let text: String

    public init(depth: Int, text: String) {
        self.depth = depth
        self.text = text
    }
}

public enum MarkdownBlock: Sendable, Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list(ordered: Bool, items: [MarkdownListItem])
    case code(language: String?, text: String)
    case quote(String)
    case table(headers: [String], rows: [[String]])
    case divider

    var plainText: String {
        switch self {
        case let .heading(_, text): return text
        case let .paragraph(text): return text
        case let .list(_, items): return items.map(\.text).joined(separator: "\n")
        case let .code(_, text): return text
        case let .quote(text): return text
        case let .table(headers, rows): return ([headers] + rows).map { $0.joined(separator: " | ") }.joined(separator: "\n")
        case .divider: return ""
        }
    }
}

/// A line-based Markdown reader. It covers what READMEs and notes actually use:
/// headings, lists, fenced code, quotes, tables, rules and paragraphs.
/// Inline emphasis is left to `AttributedString(markdown:)` at render time.
public struct MarkdownDocument: Sendable {
    public let blocks: [MarkdownBlock]
    public let sourceLineCount: Int

    public init(blocks: [MarkdownBlock], sourceLineCount: Int) {
        self.blocks = blocks
        self.sourceLineCount = sourceLineCount
    }

    public static func parse(_ text: String) -> MarkdownDocument {
        let lines = text.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.joined(separator: " ")
            blocks.append(.paragraph(joined.trimmingCharacters(in: .whitespaces)))
            paragraph.removeAll()
        }

        var index = 0
        while index < lines.count {
            let rawLine = lines[index]
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            // Fenced code
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(line.prefix(3))
                let language = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                var body: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { break }
                    body.append(candidate)
                    index += 1
                }
                blocks.append(.code(language: language.isEmpty ? nil : language, text: body.joined(separator: "\n")))
                index += 1
                continue
            }

            if line.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            // Horizontal rule
            if line == "---" || line == "***" || line == "___" {
                flushParagraph()
                blocks.append(.divider)
                index += 1
                continue
            }

            // Heading
            if line.hasPrefix("#") {
                let hashes = line.prefix { $0 == "#" }.count
                if hashes <= 6, line.dropFirst(hashes).first == " " {
                    flushParagraph()
                    let title = line.dropFirst(hashes).trimmingCharacters(in: .whitespaces)
                    blocks.append(.heading(level: hashes, text: title))
                    index += 1
                    continue
                }
            }

            // Table: a header row followed by a separator row
            if line.hasPrefix("|"), index + 1 < lines.count,
               isTableSeparator(lines[index + 1]) {
                flushParagraph()
                let headers = splitTableRow(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix("|") else { break }
                    rows.append(splitTableRow(candidate))
                    index += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            // Block quote
            if line.hasPrefix(">") {
                flushParagraph()
                var quoted: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    quoted.append(String(candidate.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n")))
                continue
            }

            // Lists
            if let firstItem = listItem(from: rawLine) {
                flushParagraph()
                var items: [MarkdownListItem] = [firstItem.item]
                let ordered = firstItem.ordered
                index += 1
                while index < lines.count {
                    if lines[index].trimmingCharacters(in: .whitespaces).isEmpty { break }
                    guard let next = listItem(from: lines[index]) else { break }
                    // A switch between bullet styles starts a new list.
                    if next.ordered != ordered { break }
                    items.append(next.item)
                    index += 1
                }
                blocks.append(.list(ordered: ordered, items: items))
                continue
            }

            paragraph.append(line)
            index += 1
        }
        flushParagraph()
        return MarkdownDocument(blocks: blocks, sourceLineCount: lines.count)
    }

    static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("|") else { return false }
        let cells = splitTableRow(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let body = cell.replacingOccurrences(of: ":", with: "")
            return !body.isEmpty && body.allSatisfy { $0 == "-" || $0 == " " }
        }
    }

    static func splitTableRow(_ line: String) -> [String] {
        var body = line.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("|") { body.removeFirst() }
        if body.hasSuffix("|") { body.removeLast() }
        return body.components(separatedBy: "|").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    static func listItem(from rawLine: String) -> (item: MarkdownListItem, ordered: Bool)? {
        let expanded = rawLine.replacingOccurrences(of: "\t", with: "    ")
        let indent = expanded.prefix { $0 == " " }.count
        let body = expanded.dropFirst(indent)
        guard !body.isEmpty else { return nil }
        let depth = min(indent / 2, 4)

        if body.hasPrefix("- ") || body.hasPrefix("* ") || body.hasPrefix("+ ") {
            return (MarkdownListItem(depth: depth, text: String(body.dropFirst(2))), false)
        }
        // "1. " / "12) "
        var digits = ""
        var cursor = body.startIndex
        while cursor < body.endIndex, body[cursor].isNumber {
            digits.append(body[cursor])
            cursor = body.index(after: cursor)
        }
        if !digits.isEmpty, cursor < body.endIndex,
           body[cursor] == "." || body[cursor] == ")" {
            let afterMarker = body.index(after: cursor)
            if afterMarker < body.endIndex, body[afterMarker] == " " {
                return (MarkdownListItem(depth: depth, text: String(body[body.index(after: afterMarker)...])), true)
            }
        }
        return nil
    }
}
