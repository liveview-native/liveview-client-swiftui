import SwiftUI

/// Modifier for making views focusable.
public enum FocusableModifier: @unchecked Sendable {
    case focusable(Bool)
}

extension FocusableModifier: RuntimeViewModifier {
    public static var baseName: String { "focusable" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "FocusableModifier")
        let isFocusable: Bool = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "isFocusable", default: true, modifier: "FocusableModifier")
        self = .focusable(isFocusable)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .focusable(let isFocusable):
            if #available(iOS 17.0, macOS 12.0, tvOS 15.0, watchOS 8.0, *) {
                _content.focusable(isFocusable)
            } else {
                _content
            }
        }
    }
}
