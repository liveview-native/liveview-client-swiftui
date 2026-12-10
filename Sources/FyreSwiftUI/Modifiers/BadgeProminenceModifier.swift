import SwiftUI

/// Modifier for setting badge prominence.
///
/// Usage:
/// ```html
/// <tabview modifiers="badgeProminence(.increased)">
/// <tabview modifiers="badgeProminence(.decreased)">
/// ```
public enum BadgeProminenceModifier: @unchecked Sendable {
    #if os(iOS) || os(macOS) || os(visionOS)
    case badgeProminence(BadgeProminence)
    #endif
}

extension BadgeProminenceModifier: RuntimeViewModifier {
    public static var baseName: String { "badgeProminence" }

    public init(syntax: ModifierCall) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "BadgeProminenceModifier")
        guard let prominence = syntax.unlabeledArgument(at: 0).flatMap({ BadgeProminence(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "BadgeProminenceModifier", argument: "prominence")
        }
        self = .badgeProminence(prominence)
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "BadgeProminenceModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        switch self {
        case .badgeProminence(let prominence):
            _content.badgeProminence(prominence)
        }
        #else
        _content
        #endif
    }
}
