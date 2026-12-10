import SwiftUI
import SwiftSyntax

/// `PreferenceModifier` is not implemented because SwiftUI's `preference(key:value:)`
/// requires a compile-time `PreferenceKey` conformance.
/// Use custom events dispatched via `FyreTabSession` to communicate child-to-parent data.
@MainActor
public enum PreferenceModifier: @unchecked Sendable {
    case notImplemented
}

extension PreferenceModifier: RuntimeViewModifier {
    public static var baseName: String { "preference" }

    public init(syntax: FunctionCallExprSyntax) throws {
        throw ModifierParseError.noMatchingVariant(
            modifier: "PreferenceModifier",
            errors: [PreferenceModifierError.notImplemented]
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        _content
    }
}

private enum PreferenceModifierError: Error, LocalizedError {
    case notImplemented

    var errorDescription: String? {
        """
        preference(key:value:) is not implemented. This modifier requires a concrete type \
        conforming to PreferenceKey, which must be defined at compile time.
        """
    }
}
