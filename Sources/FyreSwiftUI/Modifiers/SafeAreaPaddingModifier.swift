import SwiftUI
/// Modifier for adding safe area padding.
///
/// Usage:
/// ```html
/// <vstack modifiers="safeAreaPadding()">...</vstack>
/// <vstack modifiers="safeAreaPadding(20)">...</vstack>
/// <vstack modifiers="safeAreaPadding(.horizontal)">...</vstack>
/// <vstack modifiers="safeAreaPadding(.top, 10)">...</vstack>
/// <vstack modifiers="safeAreaPadding(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))">...</vstack>
/// ```
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum SafeAreaPaddingModifier: @unchecked Sendable {
    case safeAreaPaddingInsets(EdgeInsets)
    case safeAreaPaddingLength(CGFloat)
    case safeAreaPaddingEdges(Edge.Set, CGFloat?)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension SafeAreaPaddingModifier: RuntimeViewModifier {
    public static var baseName: String { "safeAreaPadding" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 2,
            modifier: "SafeAreaPaddingModifier"
        )

        guard let firstArg = syntax.unlabeledArgument(at: 0) else {
            self = .safeAreaPaddingEdges(.all, nil)
            return
        }

        if let secondArg = syntax.unlabeledArgument(at: 1) {
            guard let edges = Edge.Set(syntax: firstArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "SafeAreaPaddingModifier",
                    argument: "edges",
                    reason: "could not parse '\(firstArg.expression.boundedDescription())' as Edge.Set"
                )
            }
            if secondArg.expression.isNil {
                self = .safeAreaPaddingEdges(edges, nil)
                return
            }
            guard let length = CGFloat(finiteSyntax: secondArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "SafeAreaPaddingModifier",
                    argument: "length",
                    reason: "expected a finite CGFloat or nil"
                )
            }
            self = .safeAreaPaddingEdges(edges, length)
            return
        }

        // Single unlabeled argument: EdgeInsets, finite CGFloat, or Edge.Set
        if let insets = EdgeInsets(syntax: firstArg.expression) {
            guard insets.top.isFinite,
                  insets.leading.isFinite,
                  insets.bottom.isFinite,
                  insets.trailing.isFinite else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "SafeAreaPaddingModifier",
                    argument: "insets",
                    reason: "EdgeInsets components must be finite"
                )
            }
            self = .safeAreaPaddingInsets(insets)
            return
        }

        if let length = CGFloat(finiteSyntax: firstArg.expression) {
            self = .safeAreaPaddingLength(length)
            return
        }

        if let edges = Edge.Set(syntax: firstArg.expression) {
            self = .safeAreaPaddingEdges(edges, nil)
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "SafeAreaPaddingModifier",
            argument: "0",
            reason: "could not parse '\(firstArg.expression.boundedDescription())' as EdgeInsets, finite CGFloat, or Edge.Set"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .safeAreaPaddingInsets(let insets):
            _content.safeAreaPadding(insets)
        case .safeAreaPaddingLength(let length):
            _content.safeAreaPadding(length)
        case .safeAreaPaddingEdges(let edges, let length):
            _content.safeAreaPadding(edges, length)
        }
    }
}
