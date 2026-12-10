import SwiftUI

/// Modifier for adding badges to views.
///
/// Usage:
/// ```html
/// <tabitem modifiers="badge(5)">
/// <tabitem modifiers='badge("New")'>
/// ```
public enum BadgeModifier: @unchecked Sendable {
    case badgeCount(Int)
    case badgeString(String?)
}

extension BadgeModifier: RuntimeViewModifier {
    public static var baseName: String { "badge" }

    public init(syntax: ModifierCall) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "BadgeModifier")
        guard let arg0 = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "BadgeModifier", argument: "label or count")
        }
        if arg0.expression.isNil {
            self = .badgeString(nil)
            return
        }
        // Try parsing as Int first
        if let count = Int(syntax: arg0.expression) {
            self = .badgeCount(count)
            return
        }
        // Fall back to String
        if let text = String(syntax: arg0.expression) {
            self = .badgeString(text)
            return
        }
        throw ModifierParseError.invalidArgumentValue(
            modifier: "BadgeModifier",
            argument: "badge",
            reason: "expected Int, String, or nil"
        )
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "BadgeModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        switch self {
        case .badgeCount(let count):
            _content.badge(count)
        case .badgeString(let text):
            _content.badge(text)
        }
        #else
        _content
        #endif
    }
}
