import Foundation

/// A pragmatic, single-pass highlighter. It is deliberately not a parser: it
/// only needs to make code readable, so keywords, strings, numbers and comments
/// are enough. Unknown languages simply stay plain text.
public enum TokenKind: String, Sendable, Hashable {
    case plain
    case keyword
    case string
    case comment
    case number
    case type
}

public struct HighlightedLine: Sendable, Hashable, Identifiable {
    public struct Segment: Sendable, Hashable {
        public let text: String
        public let kind: TokenKind

        public init(_ text: String, _ kind: TokenKind) {
            self.text = text
            self.kind = kind
        }
    }

    public let id: Int
    public let segments: [Segment]

    public init(id: Int, segments: [Segment]) {
        self.id = id
        self.segments = segments
    }

    public var plainText: String {
        segments.map(\.text).joined()
    }
}

public enum SourceLanguage: String, Sendable, CaseIterable {
    case swift, cLike, python, javascript, shell, sql, markup, unknown

    public static func detect(fromExtension ext: String) -> SourceLanguage {
        switch ext.lowercased() {
        case "swift":
            return .swift
        case "c", "h", "m", "mm", "cpp", "cc", "hpp", "cs", "java", "kt", "go", "rs", "dart":
            return .cLike
        case "py", "rb", "lua":
            return .python
        case "js", "ts", "jsx", "tsx", "php", "vue", "svelte":
            return .javascript
        case "sh", "bash", "zsh", "fish", "yml", "yaml", "toml", "conf", "ini", "dockerfile":
            return .shell
        case "sql":
            return .sql
        case "html", "htm", "xml", "svg", "xib", "storyboard":
            return .markup
        default:
            return .unknown
        }
    }

    var keywords: Set<String> {
        switch self {
        case .swift:
            return ["func", "let", "var", "if", "else", "guard", "return", "for", "while", "repeat",
                    "switch", "case", "default", "struct", "class", "enum", "protocol", "extension",
                    "import", "public", "private", "internal", "fileprivate", "static", "final",
                    "init", "deinit", "self", "super", "nil", "true", "false", "try", "catch",
                    "throw", "throws", "async", "await", "in", "where", "as", "is", "some", "any",
                    "break", "continue", "defer", "typealias", "associatedtype", "inout", "mutating",
                    "override", "subscript", "lazy", "weak", "unowned", "operator", "convenience"]
        case .cLike:
            return ["int", "char", "float", "double", "void", "long", "short", "unsigned", "signed",
                    "struct", "union", "enum", "typedef", "static", "const", "extern", "if", "else",
                    "for", "while", "do", "switch", "case", "default", "return", "break", "continue",
                    "class", "public", "private", "protected", "virtual", "namespace", "using",
                    "template", "new", "delete", "nullptr", "true", "false", "auto", "func", "let",
                    "var", "import", "package", "interface", "extends", "implements", "throws"]
        case .python:
            return ["def", "class", "if", "elif", "else", "for", "while", "return", "import", "from",
                    "as", "with", "try", "except", "finally", "raise", "pass", "lambda", "yield",
                    "global", "nonlocal", "assert", "del", "in", "is", "not", "and", "or", "None",
                    "True", "False", "async", "await", "self"]
        case .javascript:
            return ["function", "const", "let", "var", "if", "else", "for", "while", "return",
                    "class", "extends", "new", "import", "export", "default", "from", "async",
                    "await", "try", "catch", "finally", "throw", "typeof", "instanceof", "null",
                    "undefined", "true", "false", "this", "switch", "case", "break", "continue"]
        case .shell:
            return ["if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "case",
                    "esac", "function", "return", "export", "local", "echo", "set", "source", "true",
                    "false"]
        case .sql:
            return ["select", "from", "where", "insert", "into", "values", "update", "set", "delete",
                    "create", "table", "drop", "alter", "join", "left", "right", "inner", "outer",
                    "on", "group", "by", "order", "having", "limit", "offset", "as", "and", "or",
                    "not", "null", "primary", "key", "index", "default"]
        case .markup:
            return []
        case .unknown:
            return []
        }
    }

    var lineComment: String? {
        switch self {
        case .python, .shell: return "#"
        case .sql: return "--"
        case .markup, .unknown: return nil
        default: return "//"
        }
    }
}

public enum SyntaxHighlighter {

    public static func highlight(_ text: String, language: SourceLanguage) -> [HighlightedLine] {
        guard language != .unknown, language != .markup else {
            return plainLines(text)
        }
        var lines: [HighlightedLine] = []
        var current: [HighlightedLine.Segment] = []
        var buffer = ""
        var bufferKind: TokenKind = .plain

        func flush() {
            guard !buffer.isEmpty else { return }
            current.append(.init(buffer, bufferKind))
            buffer = ""
        }
        func newline() {
            flush()
            lines.append(HighlightedLine(id: lines.count, segments: current))
            current = []
            bufferKind = .plain
        }
        func emit(_ character: Character, _ kind: TokenKind) {
            if character == "\n" {
                newline()
                return
            }
            if kind != bufferKind {
                flush()
                bufferKind = kind
            }
            buffer.append(character)
        }

        let characters = Array(text)
        let keywords = language.keywords
        let lineComment = language.lineComment
        var index = 0
        var inBlockComment = false

        while index < characters.count {
            let character = characters[index]

            if inBlockComment {
                emit(character, .comment)
                if character == "*", index + 1 < characters.count, characters[index + 1] == "/" {
                    emit(characters[index + 1], .comment)
                    index += 2
                    inBlockComment = false
                    continue
                }
                index += 1
                continue
            }

            if let marker = lineComment,
               character == marker.first,
               (marker.count == 1 || (index + 1 < characters.count && characters[index + 1] == marker.last)) {
                if marker.count == 2 {
                    emit(characters[index], .comment)
                    emit(characters[index + 1], .comment)
                    index += 2
                } else {
                    emit(character, .comment)
                    index += 1
                }
                while index < characters.count, characters[index] != "\n" {
                    emit(characters[index], .comment)
                    index += 1
                }
                continue
            }

            if character == "/", index + 1 < characters.count, characters[index + 1] == "*" {
                emit(character, .comment)
                emit(characters[index + 1], .comment)
                index += 2
                inBlockComment = true
                continue
            }

            if character == "\"" || character == "'" || character == "`" {
                let quote = character
                emit(character, .string)
                index += 1
                while index < characters.count {
                    let inner = characters[index]
                    emit(inner, .string)
                    if inner == "\\", index + 1 < characters.count {
                        emit(characters[index + 1], .string)
                        index += 2
                        continue
                    }
                    index += 1
                    if inner == quote { break }
                    if inner == "\n" { break }
                }
                continue
            }

            if character.isNumber {
                emit(character, .number)
                index += 1
                while index < characters.count,
                      characters[index].isHexDigit || characters[index] == "." || characters[index] == "_" {
                    emit(characters[index], .number)
                    index += 1
                }
                continue
            }

            if character.isLetter || character == "_" || character == "$" {
                var word = ""
                while index < characters.count,
                      characters[index].isLetter || characters[index].isNumber
                        || characters[index] == "_" || characters[index] == "$" {
                    word.append(characters[index])
                    index += 1
                }
                let probe = language == .sql ? word.lowercased() : word
                if keywords.contains(probe) {
                    for item in word { emit(item, .keyword) }
                } else if let first = word.first, first.isUppercase, word.count > 1,
                          language == .swift || language == .cLike {
                    for item in word { emit(item, .type) }
                } else {
                    for item in word { emit(item, .plain) }
                }
                continue
            }

            emit(character, .plain)
            index += 1
        }
        flush()
        if !current.isEmpty {
            lines.append(HighlightedLine(id: lines.count, segments: current))
        }
        return lines
    }

    public static func plainLines(_ text: String) -> [HighlightedLine] {
        text.components(separatedBy: "\n").enumerated().map { index, line in
            HighlightedLine(id: index, segments: line.isEmpty ? [] : [.init(line, .plain)])
        }
    }
}
