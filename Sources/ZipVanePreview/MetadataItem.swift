import Foundation

/// One label/value pair shown in a metadata panel. Ordered by the producer so
/// the important lines (size, duration, codec) stay at the top.
public struct MetadataItem: Identifiable, Hashable, Sendable {
    public let label: String
    public let value: String

    public init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    public var id: String { "\(label)|\(value)" }
}
