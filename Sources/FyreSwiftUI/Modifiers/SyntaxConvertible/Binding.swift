import Foundation
import SwiftUI
import SwiftSyntax

extension Binding: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Bindings cannot be created at parse time since they need runtime FyreNode access.
        // Use NodeBinding instead, which stores the attribute name and creates
        // the binding at runtime.
        return nil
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

    public init?(syntax: some SyntaxProtocol) {
        // Parse $identifier syntax (e.g., $showAlert).
        // In SwiftSyntax, $showAlert is represented as a DeclReferenceExprSyntax
        // with baseName.text == "$showAlert".
        if let declRef = syntax.as(DeclReferenceExprSyntax.self) {
            let name = declRef.baseName.text
            if name.hasPrefix("$") {
                let baseName = String(name.dropFirst())
                guard !baseName.isEmpty else { return nil }
                self.attributeName = baseName
                self.eventName = "\(baseName)Changed"
                return
            }
        }
        return nil
    }

    /// Safely encodes `{ "value": <json> }` without force-try.
    private static func encodeDetailJSON<T: Encodable>(value: T?) -> String {
        guard let value else {
            return #"{"value":null}"#
        }
        guard let data = try? JSONEncoder().encode(value),
              let jsonValue = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return #"{"value":\#(jsonValue)}"#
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
                let detailJSON = Self.encodeDetailJSON(value: newValue)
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
                let detailJSON = Self.encodeDetailJSON(value: newValue)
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
                let detailJSON = Self.encodeDetailJSON(value: newValue)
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
                let detailJSON = Self.encodeDetailJSON(value: newValue)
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
                let detailJSON = Self.encodeDetailJSON(value: newValue)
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
