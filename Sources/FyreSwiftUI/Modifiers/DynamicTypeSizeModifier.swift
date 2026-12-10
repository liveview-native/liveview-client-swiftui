import SwiftUI

/// Modifier for setting the dynamic type size.
///
/// Usage:
/// ```html
/// <text modifiers="dynamicTypeSize(.large)">Large Text</text>
/// <text modifiers="dynamicTypeSize(.accessibility1)">Accessibility Text</text>
/// ```
public enum DynamicTypeSizeModifier: @unchecked Sendable {
    case dynamicTypeSize(DynamicTypeSize)
}

extension DynamicTypeSizeModifier: RuntimeViewModifier {
    public static var baseName: String { "dynamicTypeSize" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "DynamicTypeSizeModifier")
        guard let size = syntax.unlabeledArgument(at: 0).flatMap({ DynamicTypeSize(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DynamicTypeSizeModifier", argument: "size")
        }
        self = .dynamicTypeSize(size)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .dynamicTypeSize(let size):
            _content.dynamicTypeSize(size)
        }
    }
}
