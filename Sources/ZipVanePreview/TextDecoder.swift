import Foundation
import ZipVaneL10n
#if canImport(CoreFoundation)
import CoreFoundation
#endif

/// How the bytes of a text file should be interpreted.
public enum TextEncodingOption: String, Sendable, CaseIterable, Identifiable {
    case automatic
    case utf8
    case gb18030
    case big5
    case shiftJIS
    case utf16

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: return L10n.tr("自动识别")
        case .utf8: return "UTF-8"
        case .gb18030: return "GB18030 / GBK"
        case .big5: return "Big5"
        case .shiftJIS: return "Shift-JIS"
        case .utf16: return "UTF-16"
        }
    }

    var stringEncoding: String.Encoding? {
        switch self {
        case .automatic: return nil
        case .utf8: return .utf8
        case .utf16: return .utf16
        case .gb18030:
            #if canImport(CoreFoundation)
            let cf = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
            #else
            return nil
            #endif
        case .big5:
            #if canImport(CoreFoundation)
            let cf = CFStringEncoding(CFStringEncodings.big5.rawValue)
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
            #else
            return nil
            #endif
        case .shiftJIS:
            return .shiftJIS
        }
    }
}

public struct DecodedText: Sendable {
    public let text: String
    public let encodingName: String
    public let bomLength: Int

    public init(text: String, encodingName: String, bomLength: Int = 0) {
        self.text = text
        self.encodingName = encodingName
        self.bomLength = bomLength
    }
}

/// Turns raw bytes into a string, preferring lossless UTF-8 and falling back to
/// the encodings Chinese and Japanese text files actually use.
public enum TextDecoder {

    public static func decode(_ data: Data, option: TextEncodingOption = .automatic) -> DecodedText? {
        guard !data.isEmpty else { return DecodedText(text: "", encodingName: "UTF-8", bomLength: 0) }

        if let bom = bomDecoded(data), option == .automatic {
            return bom
        }

        if option != .automatic, let encoding = option.stringEncoding,
           let text = String(data: data, encoding: encoding) {
            return DecodedText(text: text, encodingName: option.displayName)
        }

        // UTF-16 without a BOM must be checked before UTF-8: the byte stream of
        // ASCII-in-UTF-16 is valid UTF-8 with NULs, which would look "decoded".
        if data.contains(0), let utf16 = decodeBOMlessUTF16(data) { return utf16 }

        if let text = String(data: data, encoding: .utf8) {
            return DecodedText(text: text, encodingName: "UTF-8")
        }

        for option in [TextEncodingOption.gb18030, .big5, .shiftJIS] {
            guard let encoding = option.stringEncoding,
                  let text = String(data: data, encoding: encoding),
                  !text.isEmpty else { continue }
            // A wrong table usually produces a pile of replacement characters or
            // private-use glyphs; reject those instead of showing mojibake.
            if replacementRatio(text) > 0.02 { continue }
            return DecodedText(text: text, encodingName: option.displayName)
        }

        if let text = String(data: data, encoding: .isoLatin1) {
            return DecodedText(text: text, encodingName: "ISO-8859-1")
        }
        return nil
    }

    /// Binary probe used by the type detector: NUL bytes or an unusual share of
    /// control characters mean "do not render this as text".
    public static func looksBinary(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        if bomDecoded(data) != nil { return false }
        let sample = [UInt8](data.prefix(4096))
        var control = 0
        for byte in sample {
            if byte == 0 { return true }
            if byte < 0x09 || (byte > 0x0D && byte < 0x20) { control += 1 }
        }
        return Double(control) / Double(sample.count) > 0.05
    }

    static func bomDecoded(_ data: Data) -> DecodedText? {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            let body = data.dropFirst(3)
            return DecodedText(text: String(decoding: body, as: UTF8.self), encodingName: "UTF-8 (BOM)", bomLength: 3)
        }
        if bytes.starts(with: [0xFF, 0xFE, 0x00, 0x00]) {
            guard let text = String(data: data.dropFirst(4), encoding: .utf32LittleEndian) else { return nil }
            return DecodedText(text: text, encodingName: "UTF-32 LE", bomLength: 4)
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            guard let text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) else { return nil }
            return DecodedText(text: text, encodingName: "UTF-16 LE", bomLength: 2)
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            guard let text = String(data: data.dropFirst(2), encoding: .utf16BigEndian) else { return nil }
            return DecodedText(text: text, encodingName: "UTF-16 BE", bomLength: 2)
        }
        return nil
    }

    static func decodeBOMlessUTF16(_ data: Data) -> DecodedText? {
        guard data.count >= 8, data.count % 2 == 0 else { return nil }
        let sample = [UInt8](data.prefix(512))
        var evenZeros = 0
        var oddZeros = 0
        for (index, byte) in sample.enumerated() where byte == 0 {
            if index % 2 == 0 { evenZeros += 1 } else { oddZeros += 1 }
        }
        let pairs = sample.count / 2
        guard pairs > 0 else { return nil }
        if oddZeros > pairs * 8 / 10,
           let text = String(data: data, encoding: .utf16LittleEndian) {
            return DecodedText(text: text, encodingName: "UTF-16 LE")
        }
        if evenZeros > pairs * 8 / 10,
           let text = String(data: data, encoding: .utf16BigEndian) {
            return DecodedText(text: text, encodingName: "UTF-16 BE")
        }
        return nil
    }

    static func replacementRatio(_ text: String) -> Double {
        guard !text.isEmpty else { return 0 }
        var bad = 0
        for scalar in text.unicodeScalars
        where scalar.value == 0xFFFD || (0xE000...0xF8FF).contains(scalar.value) {
            bad += 1
        }
        return Double(bad) / Double(text.unicodeScalars.count)
    }
}
