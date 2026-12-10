import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for adding search functionality to views.
/// Supports:
/// - `.searchable(text: $searchText)`
/// - `.searchable(text: $searchText, prompt: "Search...")`
/// - `.searchable(text: $searchText, placement: .sidebar)`
/// - `.searchable(text: $searchText, tokens: $searchTokens, token: tokenTemplate)`
/// - `.searchable(text: $searchText, tokens: $searchTokens, suggestedTokens: $suggestions, token: tokenTemplate)`
public enum SearchableModifier: @unchecked Sendable {
    case searchable(text: NodeBinding<String>, placement: SearchFieldPlacement, prompt: String?)
    case searchableWithTokens(text: NodeBinding<String>, tokens: NodeBinding<String>, placement: SearchFieldPlacement, prompt: String?, token: ViewReference)
    case searchableWithSuggestedTokens(text: NodeBinding<String>, tokens: NodeBinding<String>, suggestedTokens: NodeBinding<String>, placement: SearchFieldPlacement, prompt: String?, token: ViewReference)
}

extension SearchableModifier: RuntimeViewModifier {
    public static var baseName: String { "searchable" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let textArg = syntax.argument(named: "text"),
              let text = NodeBinding<String>(syntax: textArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SearchableModifier", argument: "text")
        }

        let placement: SearchFieldPlacement
        if let placementArg = syntax.argument(named: "placement"),
           let parsedPlacement = SearchFieldPlacement(syntax: placementArg.expression) {
            placement = parsedPlacement
        } else {
            placement = .automatic
        }

        let prompt = syntax.argument(named: "prompt").flatMap { String(syntax: $0.expression) }

        if let tokensArg = syntax.argument(named: "tokens"),
           let tokens = NodeBinding<String>(syntax: tokensArg.expression),
           let suggestedTokensArg = syntax.argument(named: "suggestedTokens"),
           let suggestedTokens = NodeBinding<String>(syntax: suggestedTokensArg.expression),
           let tokenArg = syntax.argument(named: "token"),
           let token = ViewReference(syntax: tokenArg.expression) {
            self = .searchableWithSuggestedTokens(text: text, tokens: tokens, suggestedTokens: suggestedTokens, placement: placement, prompt: prompt, token: token)
            return
        }

        if let tokensArg = syntax.argument(named: "tokens"),
           let tokens = NodeBinding<String>(syntax: tokensArg.expression),
           let tokenArg = syntax.argument(named: "token"),
           let token = ViewReference(syntax: tokenArg.expression) {
            self = .searchableWithTokens(text: text, tokens: tokens, placement: placement, prompt: prompt, token: token)
            return
        }

        self = .searchable(text: text, placement: placement, prompt: prompt)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .searchable(let text, let placement, let prompt):
            SearchableModifierBody(text: text, placement: placement, prompt: prompt, content: _content)
        case .searchableWithTokens(let text, let tokens, let placement, let prompt, let token):
            SearchableWithTokensModifierBody(text: text, tokens: tokens, suggestedTokens: nil, placement: placement, prompt: prompt, tokenTemplate: token, content: _content)
        case .searchableWithSuggestedTokens(let text, let tokens, let suggestedTokens, let placement, let prompt, let token):
            SearchableWithTokensModifierBody(text: text, tokens: tokens, suggestedTokens: suggestedTokens, placement: placement, prompt: prompt, tokenTemplate: token, content: _content)
        }
    }
}

/// Helper view that resolves the `NodeBinding` to a real SwiftUI `Binding`.
private struct SearchableModifierBody<Content: View>: View {
    let text: NodeBinding<String>
    let placement: SearchFieldPlacement
    let prompt: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let node, let session {
            let textBinding = text.binding(node: node, session: session)
            if let prompt {
                content.searchable(text: textBinding, placement: placement, prompt: prompt)
            } else {
                content.searchable(text: textBinding, placement: placement)
            }
        } else {
            content
        }
    }
}

/// A token parsed from JSON for search tokens.
struct SearchToken: Identifiable, Hashable, Codable {
    let id: String
    let label: String
}

/// Helper view for `searchable` with tokens.
private struct SearchableWithTokensModifierBody<Content: View>: View {
    let text: NodeBinding<String>
    let tokens: NodeBinding<String>
    let suggestedTokens: NodeBinding<String>?
    let placement: SearchFieldPlacement
    let prompt: String?
    let tokenTemplate: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private func parseTokensBinding(
        _ binding: NodeBinding<String>,
        node: FyreNode,
        session: FyreTabSession
    ) -> Binding<[SearchToken]> {
        let _ = node.attributes[binding.attributeName]
        return Binding(
            get: {
                guard let jsonString = node.attributeValue(for: binding.attributeName),
                      let data = jsonString.data(using: .utf8),
                      let decoded = try? JSONDecoder().decode([SearchToken].self, from: data) else {
                    return []
                }
                return decoded
            },
            set: { newValue in
                guard let data = try? JSONEncoder().encode(newValue),
                      let jsonString = String(data: data, encoding: .utf8) else {
                    return
                }
                session.updateBinding(
                    node.id,
                    attributeName: binding.attributeName,
                    value: jsonString,
                    eventName: binding.eventName,
                    detailJSON: #"{"value":\#(jsonString)}"#
                )
            }
        )
    }

    var body: some View {
        if let node, let session {
            let textBinding = text.binding(node: node, session: session)
            #if !os(tvOS) && !os(watchOS)
            let tokensBinding = parseTokensBinding(tokens, node: node, session: session)

            if let suggestedTokens {
                let suggestedBinding = parseTokensBinding(suggestedTokens, node: node, session: session)

                if let prompt {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        suggestedTokens: suggestedBinding,
                        placement: placement,
                        prompt: prompt
                    ) { token in
                        SwiftUI.Text(token.label)
                    }
                } else {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        suggestedTokens: suggestedBinding,
                        placement: placement
                    ) { token in
                        SwiftUI.Text(token.label)
                    }
                }
            } else {
                if let prompt {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        placement: placement,
                        prompt: prompt
                    ) { token in
                        SwiftUI.Text(token.label)
                    }
                } else {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        placement: placement
                    ) { token in
                        SwiftUI.Text(token.label)
                    }
                }
            }
            #else
            if let prompt {
                content.searchable(text: textBinding, placement: placement, prompt: prompt)
            } else {
                content.searchable(text: textBinding, placement: placement)
            }
            #endif
        } else {
            content
        }
    }
}

extension SearchFieldPlacement: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            switch memberAccess.declName.baseName.text {
            case "automatic":
                self = .automatic
            #if os(iOS) || os(macOS)
            case "toolbar":
                self = .toolbar
            case "sidebar":
                self = .sidebar
            #endif
            #if os(iOS)
            case "navigationBarDrawer":
                self = .navigationBarDrawer
            #endif
            default:
                return nil
            }
            return
        }

        #if os(iOS)
        if let functionCall = syntax.as(FunctionCallExprSyntax.self),
           let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil,
           memberAccess.declName.baseName.text == "navigationBarDrawer" {
            if let displayModeArg = functionCall.arguments.first(where: { $0.label?.text == "displayMode" }),
               let displayMode = SearchFieldPlacement.NavigationBarDrawerDisplayMode(syntax: displayModeArg.expression) {
                self = .navigationBarDrawer(displayMode: displayMode)
            } else {
                self = .navigationBarDrawer(displayMode: .automatic)
            }
            return
        }
        #endif

        return nil
    }
}

#if os(iOS)
extension SearchFieldPlacement.NavigationBarDrawerDisplayMode: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else {
            return nil
        }

        switch memberAccess.declName.baseName.text {
        case "always":
            self = .always
        case "automatic":
            self = .automatic
        default:
            return nil
        }
    }
}
#endif
