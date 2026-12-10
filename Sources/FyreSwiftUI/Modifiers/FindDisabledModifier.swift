import SwiftUI

/// Modifier for disabling find/replace functionality.
///
/// Usage:
/// ```html
/// <texteditor modifiers="findDisabled()">...</texteditor>
/// <texteditor modifiers="findDisabled(true)">...</texteditor>
/// ```
#if os(iOS) || os(macOS)
@available(iOS 16.0, macOS 26.0, *)
public enum FindDisabledModifier: @unchecked Sendable {
    case findDisabled(Bool)
}

@available(iOS 16.0, macOS 26.0, *)
extension FindDisabledModifier: RuntimeViewModifier {
    public static var baseName: String { "findDisabled" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "FindDisabledModifier")
        let disabled: Bool = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "isDisabled", default: true, modifier: "FindDisabledModifier")
        self = .findDisabled(disabled)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .findDisabled(let disabled):
            _content.findDisabled(disabled)
        }
    }
}
#endif
