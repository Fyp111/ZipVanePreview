import Foundation

public struct JSONSummary: Sendable, Hashable {
    public let rootIsArray: Bool
    public let topLevelCount: Int
    public let depth: Int
    public let nodeCount: Int
    public let isValid: Bool

    public static let invalid = JSONSummary(
        rootIsArray: false, topLevelCount: 0, depth: 0, nodeCount: 0, isValid: false
    )
}

/// JSON and property-list handling: pretty printing keeps structured files
/// readable without a bespoke tree view.
public enum StructuredText {

    public static func prettyJSON(_ data: Data, sortedKeys: Bool = false) -> (text: String, summary: JSONSummary)? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        var summary = measure(object, depth: 1)
        summary = JSONSummary(
            rootIsArray: object is [Any],
            topLevelCount: (object as? [Any])?.count ?? (object as? [String: Any])?.count ?? 0,
            depth: summary.depth,
            nodeCount: summary.nodeCount,
            isValid: true
        )
        var options: JSONSerialization.WritingOptions = [.prettyPrinted, .fragmentsAllowed, .withoutEscapingSlashes]
        if sortedKeys { options.insert(.sortedKeys) }
        guard let output = try? JSONSerialization.data(withJSONObject: object, options: options),
              let text = String(data: output, encoding: .utf8) else {
            return nil
        }
        return (text, summary)
    }

    public static func minifiedJSON(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let output = try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]),
              let text = String(data: output, encoding: .utf8) else { return nil }
        return text
    }

    /// Binary or XML plists both come back as readable XML.
    public static func propertyListXML(_ data: Data) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) else {
            return nil
        }
        guard let output = try? PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: 0
        ) else { return nil }
        return String(data: output, encoding: .utf8)
    }

    static func measure(_ value: Any, depth: Int) -> JSONSummary {
        var nodes = 1
        var maxDepth = depth
        if let dictionary = value as? [String: Any] {
            for item in dictionary.values {
                let child = measure(item, depth: depth + 1)
                nodes += child.nodeCount
                maxDepth = max(maxDepth, child.depth)
            }
        } else if let array = value as? [Any] {
            for item in array {
                let child = measure(item, depth: depth + 1)
                nodes += child.nodeCount
                maxDepth = max(maxDepth, child.depth)
            }
        }
        return JSONSummary(
            rootIsArray: false, topLevelCount: 0, depth: maxDepth, nodeCount: nodes, isValid: true
        )
    }
}
