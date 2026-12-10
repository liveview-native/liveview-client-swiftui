import Foundation
import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["text", "placement", "prompt", "tokens", "suggestedTokens", "token"],
            maxUnlabeled: 0,
            modifier: "SearchableModifier"
        )

        guard let textArg = syntax.argument(named: "text"),
              let text = NodeBinding<String>(syntax: textArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SearchableModifier", argument: "text")
        }

        let placement: SearchFieldPlacement = try syntax.parseDefaultArgument(
            named: "placement",
            default: .automatic,
            modifier: "SearchableModifier"
        )
        let prompt: String? = try syntax.parseOptionalArgument(named: "prompt", modifier: "SearchableModifier")

        if let tokensArg = syntax.argument(named: "tokens") {
            guard let tokens = NodeBinding<String>(syntax: tokensArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(modifier: "SearchableModifier", argument: "tokens", reason: "expected $binding")
            }
            guard let tokenArg = syntax.argument(named: "token"),
                  let token = ViewReference(syntax: tokenArg.expression) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "SearchableModifier", argument: "token")
            }
            if let suggestedTokensArg = syntax.argument(named: "suggestedTokens") {
                guard let suggestedTokens = NodeBinding<String>(syntax: suggestedTokensArg.expression) else {
                    throw ModifierParseError.invalidArgumentValue(modifier: "SearchableModifier", argument: "suggestedTokens", reason: "expected $binding")
                }
                self = .searchableWithSuggestedTokens(text: text, tokens: tokens, suggestedTokens: suggestedTokens, placement: placement, prompt: prompt, token: token)
                return
            }
            self = .searchableWithTokens(text: text, tokens: tokens, placement: placement, prompt: prompt, token: token)
            return
        }

        if syntax.argument(named: "token") != nil || syntax.argument(named: "suggestedTokens") != nil {
            throw ModifierParseError.missingRequiredArgument(modifier: "SearchableModifier", argument: "tokens")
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

@MainActor
private enum SearchableBindingSupport {
    static let jsonEncoder = JSONEncoder()
    static let jsonDecoder = JSONDecoder()

    static func textBinding(
        for binding: NodeBinding<String>,
        node: FyreNode,
        session: FyreTabSession,
        frozen: Bool
    ) -> Binding<String> {
        let _ = node.attributes[binding.attributeName]
        let attributeName = binding.attributeName
        let eventName = binding.eventName

        return Binding(
            get: {
                node.attributeValue(for: attributeName) ?? ""
            },
            set: { newValue in
                guard !frozen else { return }
                let current = node.attributeValue(for: attributeName) ?? ""
                guard current != newValue else { return }
                let detailJSON: String
                if let encoded = try? jsonEncoder.encode(newValue),
                   let json = String(data: encoded, encoding: .utf8) {
                    detailJSON = #"{"value":\#(json)}"#
                } else {
                    detailJSON = "{}"
                }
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
}

/// Helper view that resolves the `NodeBinding` to a real SwiftUI `Binding`.
private struct SearchableModifierBody<Content: View>: View {
    let text: NodeBinding<String>
    let placement: SearchFieldPlacement
    let prompt: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        if let activeNode, let activeSession {
            let textBinding = SearchableBindingSupport.textBinding(
                for: text,
                node: activeNode,
                session: activeSession,
                frozen: frozen
            )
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
struct SearchToken: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let label: String
}

private struct SearchTokenKey: EnvironmentKey {
    static let defaultValue: SearchToken? = nil
}

extension EnvironmentValues {
    var searchToken: SearchToken? {
        get { self[SearchTokenKey.self] }
        set { self[SearchTokenKey.self] = newValue }
    }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private func parseTokensBinding(
        _ binding: NodeBinding<String>,
        node: FyreNode,
        session: FyreTabSession,
        frozen: Bool
    ) -> Binding<[SearchToken]> {
        let _ = node.attributes[binding.attributeName]
        return Binding(
            get: {
                guard let jsonString = node.attributeValue(for: binding.attributeName),
                      let data = jsonString.data(using: .utf8),
                      let decoded = try? SearchableBindingSupport.jsonDecoder.decode([SearchToken].self, from: data) else {
                    return []
                }
                return decoded
            },
            set: { newValue in
                guard !frozen else { return }
                guard let data = try? SearchableBindingSupport.jsonEncoder.encode(newValue),
                      let jsonString = String(data: data, encoding: .utf8) else {
                    return
                }
                guard node.attributeValue(for: binding.attributeName) != jsonString else {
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

    @ViewBuilder
    private func renderToken(
        _ token: SearchToken,
        node: FyreNode,
        session: FyreTabSession,
        namespace: Namespace.ID?
    ) -> some View {
        let boundContext = FyreRenderContext(
            session: session,
            node: node,
            namespace: namespace,
            isFrozenSnapshot: isFrozenSnapshot || fyreContext.isFrozenSnapshot
        )
        if let templateName = tokenTemplate.reference, node.hasTemplate(templateName) {
            tokenTemplate
                .environment(\.searchToken, token)
                .environment(\.fyreStackAxis, nil)
                .environment(\.fyreContext, boundContext)
                .environment(node)
                .fyreSessionEnvironment(session, namespace: namespace)
        } else {
            SwiftUI.Text(token.label)
        }
    }

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let activeNamespace = fyreNamespace ?? fyreContext.namespace
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        if let activeNode, let activeSession {
            let textBinding = SearchableBindingSupport.textBinding(
                for: text,
                node: activeNode,
                session: activeSession,
                frozen: frozen
            )
            #if !os(tvOS) && !os(watchOS)
            let tokensBinding = parseTokensBinding(tokens, node: activeNode, session: activeSession, frozen: frozen)

            if let suggestedTokens {
                let suggestedBinding = parseTokensBinding(suggestedTokens, node: activeNode, session: activeSession, frozen: frozen)

                if let prompt {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        suggestedTokens: suggestedBinding,
                        placement: placement,
                        prompt: prompt
                    ) { token in
                        renderToken(token, node: activeNode, session: activeSession, namespace: activeNamespace)
                    }
                } else {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        suggestedTokens: suggestedBinding,
                        placement: placement
                    ) { token in
                        renderToken(token, node: activeNode, session: activeSession, namespace: activeNamespace)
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
                        renderToken(token, node: activeNode, session: activeSession, namespace: activeNamespace)
                    }
                } else {
                    content.searchable(
                        text: textBinding,
                        tokens: tokensBinding,
                        placement: placement
                    ) { token in
                        renderToken(token, node: activeNode, session: activeSession, namespace: activeNamespace)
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
    public init?(syntax: ModifierExpr) {
        if let name = syntax.memberName(allowingBase: "SearchFieldPlacement") {
            switch name {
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
        if case .call(let functionCall) = syntax,
           functionCall.callee.memberName(allowingBase: "SearchFieldPlacement") == "navigationBarDrawer" {
            if let displayModeArg = functionCall.argument(named: "displayMode") {
                guard functionCall.arguments.count == 1,
                      let displayMode = SearchFieldPlacement.NavigationBarDrawerDisplayMode(syntax: displayModeArg.expression) else {
                    return nil
                }
                self = .navigationBarDrawer(displayMode: displayMode)
            } else if functionCall.arguments.isEmpty {
                self = .navigationBarDrawer(displayMode: .automatic)
            } else {
                return nil
            }
            return
        }
        #endif

        return nil
    }
}

#if os(iOS)
extension SearchFieldPlacement.NavigationBarDrawerDisplayMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: [
            "SearchFieldPlacement.NavigationBarDrawerDisplayMode",
            "NavigationBarDrawerDisplayMode"
        ]) else {
            return nil
        }

        switch name {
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
