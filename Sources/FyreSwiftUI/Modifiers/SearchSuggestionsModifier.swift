import SwiftUI
/// Modifier for adding search suggestions to searchable views.
///
/// Usage:
/// ```html
/// <list modifiers='searchable(text: $searchText).searchSuggestions(suggestions)'>
///     <text template="suggestions">Suggestion 1</text>
///     <text template="suggestions">Suggestion 2</text>
/// </list>
/// ```
///
/// Supports:
/// - `.searchSuggestions(viewReference)` - display suggestions from a template
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
public enum SearchSuggestionsModifier: @unchecked Sendable {
    case searchSuggestions(suggestions: ViewReference)
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension SearchSuggestionsModifier: RuntimeViewModifier {
    public static var baseName: String { "searchSuggestions" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "SearchSuggestionsModifier"
        )
        guard let suggestionsArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SearchSuggestionsModifier", argument: "suggestions")
        }
        guard let suggestions = ViewReference(syntax: suggestionsArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SearchSuggestionsModifier",
                argument: "suggestions",
                reason: "expected a template slot identifier"
            )
        }

        self = .searchSuggestions(suggestions: suggestions)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .searchSuggestions(let suggestions):
            SearchSuggestionsHost(suggestions: suggestions, content: _content)
        }
    }
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
private struct SearchSuggestionsHost<Content: View>: View {
    let suggestions: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let boundContext = activeNode.map { fyreContext.withNode($0) } ?? fyreContext

        content.searchSuggestions {
            suggestions
                .environment(activeNode)
                .environment(\.fyreContext, boundContext)
                .environment(\.fyreStackAxis, nil)
        }
    }
}
