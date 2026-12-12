import Foundation
import SwiftUI

extension Binding: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Bindings cannot be created at parse time since they need runtime FyreNode access.
        // Use NodeBinding instead, which stores the attribute name and creates
        // the binding at runtime.
        return nil
    }
}

/// Shared JSON detail encoding helpers for ``NodeBinding``.
///
/// Fast-paths primitive types (`Bool`, `Int`, `Double`, `CGFloat`, `String`, `String?`)
/// without allocating a `JSONEncoder`, and reuses a single `@MainActor` `JSONEncoder`
/// for any generic `Encodable` fallback.
private enum NodeBindingJSON {
    @MainActor
    private static let sharedEncoder = JSONEncoder()

    static func encodeDetailJSON(_ value: Bool) -> String {
        value ? #"{"value":true}"# : #"{"value":false}"#
    }

    static func encodeDetailJSON(_ value: Int) -> String {
        #"{"value":\#(value)}"#
    }

    static func encodeDetailJSON(_ value: Double) -> String {
        guard value.isFinite else { return "{}" }
        let normalized = value == 0 ? 0.0 : value
        return #"{"value":\#(normalized)}"#
    }

    static func encodeDetailJSON(_ value: CGFloat) -> String {
        encodeDetailJSON(Double(value))
    }

    static func encodeDetailJSON(_ value: String) -> String {
        var result = #"{"value":""#
        result.reserveCapacity(value.utf8.count + 12)
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: // '"'
                result.append("\\\"")
            case 0x5C: // '\'
                result.append("\\\\")
            case 0x08: // '\b'
                result.append("\\b")
            case 0x0C: // '\f'
                result.append("\\f")
            case 0x0A: // '\n'
                result.append("\\n")
            case 0x0D: // '\r'
                result.append("\\r")
            case 0x09: // '\t'
                result.append("\\t")
            case 0x00...0x1F:
                let hex = String(scalar.value, radix: 16, uppercase: false)
                result.append(hex.count == 1 ? "\\u000\(hex)" : "\\u00\(hex)")
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        result.append("\"}")
        return result
    }

    static func encodeDetailJSON(_ value: String?) -> String {
        guard let value else {
            return #"{"value":null}"#
        }
        return encodeDetailJSON(value)
    }

    @MainActor
    static func encodeDetailJSON<T: Encodable>(generic value: T?) -> String {
        guard let value else {
            return #"{"value":null}"#
        }
        guard let data = try? sharedEncoder.encode(value),
              let jsonValue = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return #"{"value":\#(jsonValue)}"#
    }
}

/// A binding reference parsed from `$identifier` syntax.
///
/// This type preserves the exact camelCase attribute name extracted from `$identifier`.
/// At runtime, use `binding(node:session:)` to create a SwiftUI `Binding`
/// that reads from the node's attributes and dispatches binding updates via `FyreTabSession`.
///
/// ## Usage in Markup
/// ```html
/// <VStack style="alert('Delete?', isPresented: $showAlert, actions: deleteActions)" />
/// ```
///
/// The `$showAlert` syntax creates a `NodeBinding` with `attributeName = "showAlert"`
/// and `eventName = "showAlertChanged"`.
public struct NodeBinding<Value>: @unchecked Sendable, SyntaxConvertible {
    /// Exact camelCase attribute name (e.g. `"showAlert"`).
    public let attributeName: String

    /// Event name derived from `attributeName` (e.g. `"showAlertChanged"`).
    public let eventName: String

    public init(attributeName: String) {
        self.attributeName = attributeName
        self.eventName = "\(attributeName)Changed"
    }

    public init?(syntax: ModifierExpr) {
        switch syntax {
        case .identifier(let name) where name.hasPrefix("$"):
            // Parse $identifier syntax (e.g., $showAlert).
            // In ModifierExpr, $showAlert is represented as `.identifier("$showAlert")`.
            let baseName = String(name.dropFirst())
            guard !baseName.isEmpty else { return nil }
            self.attributeName = baseName
            self.eventName = "\(baseName)Changed"
        case .attr(let attrName, _, _):
            // Accept legacy two-way attr(showSheet) binding alias (e.g., sheet(isPresented: attr(showSheet), content: :sheet)).
            guard !attrName.isEmpty else { return nil }
            self.attributeName = attrName
            self.eventName = "\(attrName)Changed"
        default:
            return nil
        }
    }

    /// Creates a SwiftUI `Binding<Bool>` connected to `node`'s attribute and `session`.
    @MainActor
    public func binding(node: FyreNode, session: FyreTabSession) -> Binding<Value> where Value == Bool {
        // Establish @Observable tracking on node.attributes during view body evaluation.
        let _ = node.attributes[self.attributeName]

        let attributeName = self.attributeName
        let eventName = self.eventName

        return Binding(
            get: {
                node.boolAttribute(attributeName)
            },
            set: { newValue in
                let detailJSON = NodeBindingJSON.encodeDetailJSON(newValue)
                session.updateBinding(
                    node.id,
                    attributeName: attributeName,
                    value: newValue ? "true" : nil,
                    eventName: eventName,
                    detailJSON: detailJSON
                )
            }
        )
    }

    /// Creates a SwiftUI `Binding<Bool>` connected to `node`'s attribute and `session`,
    /// or returns a safe no-op binding defaulting to `false` if either is `nil`.
    @MainActor
    public func binding(node: FyreNode?, session: FyreTabSession?) -> Binding<Value> where Value == Bool {
        guard let node, let session else {
            return .constant(false)
        }
        return binding(node: node, session: session)
    }

    /// Creates a SwiftUI `Binding<String>` connected to `node`'s attribute and `session`.
    @MainActor
    public func binding(node: FyreNode, session: FyreTabSession) -> Binding<Value> where Value == String {
        let _ = node.attributes[self.attributeName]

        let attributeName = self.attributeName
        let eventName = self.eventName

        return Binding(
            get: {
                node.attributeValue(for: attributeName) ?? ""
            },
            set: { newValue in
                let detailJSON = NodeBindingJSON.encodeDetailJSON(newValue)
                session.updateBinding(
                    node.id,
                    attributeName: attributeName,
                    value: newValue,
                    eventName: eventName,
                    detailJSON: detailJSON
                )
            }
        )
    }

    /// Creates a SwiftUI `Binding<String>` connected to `node`'s attribute and `session`,
    /// or returns a safe no-op binding defaulting to `""` if either is `nil`.
    @MainActor
    public func binding(node: FyreNode?, session: FyreTabSession?) -> Binding<Value> where Value == String {
        guard let node, let session else {
            return .constant("")
        }
        return binding(node: node, session: session)
    }

    /// Creates a SwiftUI `Binding<String?>` connected to `node`'s attribute and `session`.
    @MainActor
    public func binding(node: FyreNode, session: FyreTabSession) -> Binding<Value> where Value == String? {
        let _ = node.attributes[self.attributeName]

        let attributeName = self.attributeName
        let eventName = self.eventName

        return Binding(
            get: {
                node.attributeValue(for: attributeName)
            },
            set: { newValue in
                let detailJSON = NodeBindingJSON.encodeDetailJSON(newValue)
                session.updateBinding(
                    node.id,
                    attributeName: attributeName,
                    value: newValue,
                    eventName: eventName,
                    detailJSON: detailJSON
                )
            }
        )
    }

    /// Creates a SwiftUI `Binding<String?>` connected to `node`'s attribute and `session`,
    /// or returns a safe no-op binding defaulting to `nil` if either is `nil`.
    @MainActor
    public func binding(node: FyreNode?, session: FyreTabSession?) -> Binding<Value> where Value == String? {
        guard let node, let session else {
            return .constant(nil)
        }
        return binding(node: node, session: session)
    }

    /// Creates a SwiftUI `Binding<Double>` connected to `node`'s attribute and `session`.
    @MainActor
    public func binding(node: FyreNode, session: FyreTabSession) -> Binding<Value> where Value == Double {
        let _ = node.attributes[self.attributeName]

        let attributeName = self.attributeName
        let eventName = self.eventName

        return Binding(
            get: {
                guard let raw = node.attributeValue(for: attributeName),
                      let parsed = Double(raw),
                      parsed.isFinite else {
                    return 0
                }
                return parsed
            },
            set: { newValue in
                guard newValue.isFinite else { return }
                let detailJSON = NodeBindingJSON.encodeDetailJSON(newValue)
                session.updateBinding(
                    node.id,
                    attributeName: attributeName,
                    value: String(newValue),
                    eventName: eventName,
                    detailJSON: detailJSON
                )
            }
        )
    }

    /// Creates a SwiftUI `Binding<Double>` connected to `node`'s attribute and `session`,
    /// or returns a safe no-op binding defaulting to `0` if either is `nil`.
    @MainActor
    public func binding(node: FyreNode?, session: FyreTabSession?) -> Binding<Value> where Value == Double {
        guard let node, let session else {
            return .constant(0)
        }
        return binding(node: node, session: session)
    }

    /// Creates a SwiftUI `Binding<Int>` connected to `node`'s attribute and `session`.
    @MainActor
    public func binding(node: FyreNode, session: FyreTabSession) -> Binding<Value> where Value == Int {
        let _ = node.attributes[self.attributeName]

        let attributeName = self.attributeName
        let eventName = self.eventName

        return Binding(
            get: {
                node.attributeValue(for: attributeName).flatMap(Int.init) ?? 0
            },
            set: { newValue in
                let detailJSON = NodeBindingJSON.encodeDetailJSON(newValue)
                session.updateBinding(
                    node.id,
                    attributeName: attributeName,
                    value: String(newValue),
                    eventName: eventName,
                    detailJSON: detailJSON
                )
            }
        )
    }

    /// Creates a SwiftUI `Binding<Int>` connected to `node`'s attribute and `session`,
    /// or returns a safe no-op binding defaulting to `0` if either is `nil`.
    @MainActor
    public func binding(node: FyreNode?, session: FyreTabSession?) -> Binding<Value> where Value == Int {
        guard let node, let session else {
            return .constant(0)
        }
        return binding(node: node, session: session)
    }
}
