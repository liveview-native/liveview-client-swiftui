import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for binding search focus state to a view.
/// Syncs search focus through `FyreTabSession.setFocus` and `NodeBinding`.
#if os(iOS) || os(macOS) || os(visionOS)
@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
public enum SearchFocusedModifier: @unchecked Sendable {
    case searchFocusedBool(NodeBinding<Bool>)
    case searchFocusedEquals(NodeBinding<String>, equals: String)
}

@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
extension SearchFocusedModifier: RuntimeViewModifier {
    public static var baseName: String { "searchFocused" }

    public init(syntax: FunctionCallExprSyntax) throws {
        if let binding = syntax.arguments.first.flatMap({ NodeBinding<String>(syntax: $0.expression) }),
           let equalsArg = syntax.argument(named: "equals"),
           let equalsValue = equalsArg.expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
            ?? String(syntax: equalsArg.expression) {
            self = .searchFocusedEquals(binding, equals: equalsValue)
            return
        }

        if let binding = syntax.arguments.first.flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) {
            self = .searchFocusedBool(binding)
            return
        }

        throw ModifierParseError.noMatchingVariant(modifier: "SearchFocusedModifier", errors: [])
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .searchFocusedBool(let binding):
            SearchFocusedBoolBody(binding: binding, content: _content)
        case .searchFocusedEquals(let binding, let equals):
            SearchFocusedEqualsBody(binding: binding, equals: equals, content: _content)
        }
    }
}

// MARK: - Boolean Search Focus

@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
private struct SearchFocusedBoolBody<Content: View>: View {
    let binding: NodeBinding<Bool>
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        if let node, let session {
            content
                .searchFocused($isSearchFocused)
                .onChange(of: isSearchFocused) { _, newValue in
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
                    isSearchFocused = node.boolAttribute(binding.attributeName)
                }
                .onChange(of: node.attributes[binding.attributeName]) { _, _ in
                    isSearchFocused = node.boolAttribute(binding.attributeName)
                }
        } else {
            content
        }
    }
}

// MARK: - Enum-style Search Focus

@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
private struct SearchFocusedEqualsBody<Content: View>: View {
    let binding: NodeBinding<String>
    let equals: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var focusedField: String?

    var body: some View {
        if let node, let session {
            content
                .searchFocused($focusedField, equals: equals)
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
#endif
