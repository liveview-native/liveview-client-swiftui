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
        var errors: [Error] = []

        // Try focused($binding, equals: .value) or focused($binding, equals: "value")
        if let equalsArg = syntax.argument(named: "equals") {
            do {
                try syntax.validateArguments(allowedLabels: ["equals"], maxUnlabeled: 1, modifier: "FocusedModifier")
                guard let binding = syntax.unlabeledArgument(at: 0).flatMap({ NodeBinding<String>(syntax: $0.expression) }) else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "FocusedModifier", argument: "binding")
                }
                guard let equalsValue = equalsArg.expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
                    ?? String(syntax: equalsArg.expression) else {
                    throw ModifierParseError.invalidArgumentValue(modifier: "FocusedModifier", argument: "equals", reason: "expected member access or string literal")
                }
                self = .focusedEquals(binding, equals: equalsValue)
                return
            } catch {
                errors.append(error)
                throw ModifierParseError.noMatchingVariant(modifier: "FocusedModifier", errors: errors)
            }
        }

        // Try focused($binding) for Bool
        do {
            try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "FocusedModifier")
            guard syntax.arguments.count == 1,
                  let binding = syntax.unlabeledArgument(at: 0).flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "FocusedModifier", argument: "binding")
            }
            self = .focusedBool(binding)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "FocusedModifier", errors: errors)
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
                    if newValue == equals {
                        session.setFocus(node.id)
                        let detailJSON: String
                        if let encoded = try? JSONEncoder().encode(equals),
                           let json = String(data: encoded, encoding: .utf8) {
                            detailJSON = #"{"value":\#(json)}"#
                        } else {
                            detailJSON = #"{"value":null}"#
                        }
                        session.updateBinding(
                            node.id,
                            attributeName: binding.attributeName,
                            value: equals,
                            eventName: binding.eventName,
                            detailJSON: detailJSON
                        )
                    } else if node.attributeValue(for: binding.attributeName) == equals {
                        // Only clear focus and binding if this field still owns the active focus value.
                        session.setFocus(nil)
                        session.updateBinding(
                            node.id,
                            attributeName: binding.attributeName,
                            value: nil,
                            eventName: binding.eventName,
                            detailJSON: #"{"value":null}"#
                        )
                    }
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
