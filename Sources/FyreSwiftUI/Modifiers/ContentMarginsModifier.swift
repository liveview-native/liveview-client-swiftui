import SwiftUI

/// Modifier for setting content margins on scroll views.
///
/// Usage:
/// ```html
/// <scrollview modifiers="contentMargins(20)">...</scrollview>
/// <scrollview modifiers="contentMargins(.horizontal, 16)">...</scrollview>
/// <scrollview modifiers="contentMargins(10, for: .scrollContent)">...</scrollview>
/// ```
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
public enum ContentMarginsModifier: @unchecked Sendable {
    case contentMarginsLength(CGFloat, for: ContentMarginPlacement)
    case contentMarginsEdges(Edge.Set, CGFloat?, for: ContentMarginPlacement)
    case contentMarginsInsets(Edge.Set, EdgeInsets, for: ContentMarginPlacement)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension ContentMarginsModifier: RuntimeViewModifier {
    public static var baseName: String { "contentMargins" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["for"], maxUnlabeled: 2, modifier: "ContentMarginsModifier")
        let placement: ContentMarginPlacement = try syntax.parseDefaultArgument(
            named: "for",
            default: .automatic,
            modifier: "ContentMarginsModifier"
        )

        guard let firstArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ContentMarginsModifier", argument: "length or edges")
        }

        if let secondArg = syntax.unlabeledArgument(at: 1) {
            guard let edges = Edge.Set(syntax: firstArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ContentMarginsModifier",
                    argument: "edges",
                    reason: "could not parse '\(firstArg.expression.boundedDescription())' as Edge.Set"
                )
            }
            if secondArg.expression.isNil {
                self = .contentMarginsEdges(edges, nil, for: placement)
                return
            }
            if let insets = EdgeInsets(syntax: secondArg.expression),
               insets.top.isFinite, insets.leading.isFinite, insets.bottom.isFinite, insets.trailing.isFinite {
                self = .contentMarginsInsets(edges, insets, for: placement)
                return
            }
            if let length = CGFloat(finiteSyntax: secondArg.expression) {
                self = .contentMarginsEdges(edges, length, for: placement)
                return
            }
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ContentMarginsModifier",
                argument: "length",
                reason: "expected a finite CGFloat, EdgeInsets, or nil"
            )
        }

        if firstArg.expression.isNil {
            self = .contentMarginsEdges(.all, nil, for: placement)
            return
        }
        if let insets = EdgeInsets(syntax: firstArg.expression),
           insets.top.isFinite, insets.leading.isFinite, insets.bottom.isFinite, insets.trailing.isFinite {
            self = .contentMarginsInsets(.all, insets, for: placement)
            return
        }
        if let length = CGFloat(finiteSyntax: firstArg.expression) {
            self = .contentMarginsLength(length, for: placement)
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "ContentMarginsModifier",
            argument: "length",
            reason: "expected a finite CGFloat, EdgeInsets, nil, or (edges, length/insets)"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .contentMarginsLength(let length, for: let placement):
            if length.isFinite {
                _content.contentMargins(length, for: placement)
            } else {
                _content
            }
        case .contentMarginsEdges(let edges, let length, for: let placement):
            if let length {
                if length.isFinite {
                    _content.contentMargins(edges, length, for: placement)
                } else {
                    _content
                }
            } else {
                _content.contentMargins(edges, Optional<CGFloat>.none, for: placement)
            }
        case .contentMarginsInsets(let edges, let insets, for: let placement):
            if insets.top.isFinite, insets.leading.isFinite, insets.bottom.isFinite, insets.trailing.isFinite {
                _content.contentMargins(edges, insets, for: placement)
            } else {
                _content
            }
        }
    }
}
#endif
