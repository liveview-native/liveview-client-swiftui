import SwiftUI
/// Modifier for controlling persistent system overlay visibility.
///
/// Usage:
/// ```html
/// <vstack modifiers="persistentSystemOverlays(.hidden)">...</vstack>
/// <vstack modifiers="persistentSystemOverlays(.visible)">...</vstack>
/// <vstack modifiers="persistentSystemOverlays(.automatic)">...</vstack>
/// ```
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
public enum PersistentSystemOverlaysModifier: @unchecked Sendable {
    case persistentSystemOverlays(Visibility)
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension PersistentSystemOverlaysModifier: RuntimeViewModifier {
    public static var baseName: String { "persistentSystemOverlays" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "PersistentSystemOverlaysModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "PersistentSystemOverlaysModifier", argument: "visibility")
        }
        guard let visibility = Visibility(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PersistentSystemOverlaysModifier",
                argument: "visibility",
                reason: "could not parse '\(arg.expression.boundedDescription())' as Visibility"
            )
        }
        self = .persistentSystemOverlays(visibility)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .persistentSystemOverlays(let visibility):
            _content.persistentSystemOverlays(visibility)
        }
    }
}
