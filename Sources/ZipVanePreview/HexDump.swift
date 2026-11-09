import Foundation

public struct HexRow: Sendable, Identifiable, Hashable {
    public let id: Int
    public let offset: String
    public let hex: String
    public let ascii: String

    public init(id: Int, offset: String, hex: String, ascii: String) {
        self.id = id
        self.offset = offset
        self.hex = hex
        self.ascii = ascii
    }
}

/// Classic offset / hex / ASCII dump for files no renderer understands.
public enum HexDump {

    public static func rows(_ data: Data, bytesPerRow: Int = 16) -> [HexRow] {
        guard bytesPerRow > 0 else { return [] }
        var rows: [HexRow] = []
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + bytesPerRow, bytes.count)
            let slice = bytes[offset..<end]
            var hex = ""
            for (index, byte) in slice.enumerated() {
                if index > 0 { hex += index % 8 == 0 ? "  " : " " }
                hex += String(format: "%02X", byte)
            }
            let padding = (bytesPerRow - slice.count) * 3 + ((bytesPerRow - slice.count) / 8)
            if padding > 0 { hex += String(repeating: " ", count: padding) }
            let ascii = slice.map { byte -> String in
                (0x20...0x7E).contains(byte) ? String(UnicodeScalar(byte)) : "."
            }.joined()
            rows.append(
                HexRow(
                    id: rows.count,
                    offset: String(format: "%08X", offset),
                    hex: hex,
                    ascii: ascii
                )
            )
            offset = end
        }
        return rows
    }

    public static func rows(url: URL, limit: Int = 4096) throws -> (rows: [HexRow], total: Int64) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit) ?? Data()
        let total = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        return (rows(data), total)
    }
}
