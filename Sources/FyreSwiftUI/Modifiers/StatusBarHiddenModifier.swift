import SwiftUI
/// Modifier for hiding the status bar (iOS only).
///
/// Usage:
/// ```html
/// <vstack modifiers="statusBarHidden()">
/// <vstack modifiers="statusBarHidden(true)">
/// <vstack modifiers="statusBarHidden(false)">
/// ```
#if os(iOS)
public enum StatusBarHiddenModifier: @unchecked Sendable {
    case statusBarHidden(Bool)
}

extension StatusBarHiddenModifier: RuntimeViewModifier {
    public static var baseName: String { "statusBarHidden" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "StatusBarHiddenModifier"
        )
        let hidden: Bool = try syntax.parseDefaultUnlabeledArgument(
            at: 0,
            name: "hidden",
            default: true,
            modifier: "StatusBarHiddenModifier"
        )
        self = .statusBarHidden(hidden)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .statusBarHidden(let hidden):
            _content.statusBarHidden(hidden)
        }
    }
}
#endif
