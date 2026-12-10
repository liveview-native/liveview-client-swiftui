import SwiftUI
import FyreBridge

/// Modifier for adding basic search functionality to views.
///
/// This is a simplified version of `searchable` that provides basic search with just a text binding.
/// For more advanced search features (placement, prompt, tokens), use `searchable` instead.
///
/// Usage:
/// - `.search(text: $searchText)` - basic search with binding
///
/// JavaScript integration:
/// ```javascript
/// // Listen for search text changes
/// element.addEventListener("searchtextchanged", (event) => {
///     console.log("Search text:", event.detail.value);
/// });
///
/// // Set search text
/// element.setAttribute("searchtext", "query");
/// ```
public enum SearchModifier: @unchecked Sendable {
    case search(text: NodeBinding<String>)
}

extension SearchModifier: RuntimeViewModifier {
    public static var baseName: String { "search" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["text"],
            maxUnlabeled: 0,
            modifier: "SearchModifier"
        )
        // Parse text binding (required)
        guard let textArg = syntax.argument(named: "text") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SearchModifier", argument: "text")
        }
        guard let text = NodeBinding<String>(syntax: textArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SearchModifier",
                argument: "text",
                reason: "expected a $binding reference"
            )
        }

        self = .search(text: text)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .search(let text):
            SearchModifierBody(text: text, content: _content)
        }
    }
}

/// Helper view that resolves the NodeBinding to a real Binding
private struct SearchModifierBody<Content: View>: View {
    let text: NodeBinding<String>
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
            let binding: Binding<String> = if frozen {
                Binding(
                    get: { activeNode.attributeValue(for: text.attributeName) ?? "" },
                    set: { _ in }
                )
            } else {
                text.binding(node: activeNode, session: activeSession)
            }
            content.searchable(text: binding)
        } else {
            content
        }
    }
}
