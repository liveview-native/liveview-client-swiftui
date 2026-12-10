import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for binding focus state to a view.
/// Wires focus transitions through `FyreTabSession.setFocus` and `NodeBinding`.
public enum FocusedModifier: @unchecked Sendable {
    case focusedBool(NodeBinding<Bool>)
    case focusedEquals(NodeBinding<String>, equals: String)
}

extension FocusedModifier: RuntimeViewModifier {
    public static var baseName: String { "focused" }

    public init(syntax: FunctionCallExprSyntax) throws {
        // Try focused($binding, equals: .value) or focused($binding, equals: "value")
        if let binding = syntax.arguments.first.flatMap({ NodeBinding<String>(syntax: $0.expression) }),
           let equalsArg = syntax.argument(named: "equals"),
           let equalsValue = equalsArg.expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
            ?? String(syntax: equalsArg.expression) {
            self = .focusedEquals(binding, equals: equalsValue)
            return
        }

        // Try focused($binding) for Bool
        if let binding = syntax.arguments.first.flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) {
            self = .focusedBool(binding)
            return
        }

        throw ModifierParseError.noMatchingVariant(modifier: "FocusedModifier", errors: [])
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .focusedBool(let binding):
            FocusedBoolBody(binding: binding, content: _content)
        case .focusedEquals(let binding, let equals):
            FocusedEqualsBody(binding: binding, equals: equals, content: _content)
        }
    }
}

// MARK: - Boolean Focus

private struct FocusedBoolBody<Content: View>: View {
    let binding: NodeBinding<Bool>
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var isFocused: Bool

    var body: some View {
        if let node, let session {
            content
                .focused($isFocused)
                .onChange(of: isFocused) { _, newValue in
                    session.setFocus(newValue ? node.id : nil)
                    session.updateBinding(
                        node.id,
                        attributeName: binding.attributeName,
                        value: newValue ? "true" : nil,
                        eventName: binding.eventName,
                        detailJSON: #"{"value":\#(newValue ? "true" : "false")}"#
                    )
                }
                .onAppear {
                    isFocused = node.boolAttribute(binding.attributeName)
                }
                .onChange(of: node.attributes[binding.attributeName]) { _, _ in
                    isFocused = node.boolAttribute(binding.attributeName)
                }
        } else {
            content
        }
    }
}

// MARK: - Enum-style Focus

private struct FocusedEqualsBody<Content: View>: View {
    let binding: NodeBinding<String>
    let equals: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var focusedField: String?

    var body: some View {
        if let node, let session {
            content
                .focused($focusedField, equals: equals)
                .onChange(of: focusedField) { _, newValue in
                    session.setFocus(newValue == equals ? node.id : nil)
                    let detailJSON: String
                    if let value = newValue,
                       let encoded = try? JSONEncoder().encode(value),
                       let json = String(data: encoded, encoding: .utf8) {
                        detailJSON = #"{"value":\#(json)}"#
                    } else {
                        detailJSON = #"{"value":null}"#
                    }
                    session.updateBinding(
                        node.id,
                        attributeName: binding.attributeName,
                        value: newValue,
                        eventName: binding.eventName,
                        detailJSON: detailJSON
                    )
                }
                .onAppear {
                    if node.attributeValue(for: binding.attributeName) == equals {
                        focusedField = equals
                    }
                }
                .onChange(of: node.attributes[binding.attributeName]) { _, newValue in
                    if newValue == equals {
                        focusedField = equals
                    } else if focusedField == equals {
                        focusedField = nil
                    }
                }
        } else {
            content
        }
    }
}
