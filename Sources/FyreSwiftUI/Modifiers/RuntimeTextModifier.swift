import SwiftUI

/// Protocol for modifiers that can be applied directly to `SwiftUI.Text` (not just `View`).
@MainActor
public protocol RuntimeTextModifier {
    /// The base name of the modifier function (e.g., `"bold"`, `"italic"`).
    static var baseName: String { get }

    /// Initialize from modifier call syntax.
    init(syntax: ModifierCall) throws

    /// Whether this parsed variant can be applied directly to `SwiftUI.Text`.
    ///
    /// Returning `false` instructs `ParsedModifierCollection.applyToText(_:)` to fall
    /// through to the `RuntimeViewModifier` barrier (when available) instead of dropping
    /// arguments that only exist on `View` overloads (such as multi-argument `foregroundStyle`).
    var supportsDirectTextApplication: Bool { get }

    /// Apply the modifier to `Text` content.
    func textBody(content: SwiftUI.Text) -> SwiftUI.Text

    /// Context-aware variant receiving `fontRegistry` so custom fonts can observe
    /// per-family remote font revisions and resolve CSS `@font-face` aliases.
    func textBody(
        content: SwiftUI.Text,
        fontRegistry: FyreFontRegistry?
    ) -> (text: SwiftUI.Text, shouldHideForBlockDisplay: Bool)
}

public extension RuntimeTextModifier {
    var supportsDirectTextApplication: Bool { true }

    func textBody(
        content: SwiftUI.Text,
        fontRegistry: FyreFontRegistry?
    ) -> (text: SwiftUI.Text, shouldHideForBlockDisplay: Bool) {
        (textBody(content: content), false)
    }
}

/// Type-erased wrapper for `RuntimeTextModifier`.
@MainActor
public struct AnyRuntimeTextModifier: @unchecked Sendable {
    public let supportsDirectTextApplication: Bool
    private let _textBody: @MainActor (SwiftUI.Text, FyreFontRegistry?) -> (text: SwiftUI.Text, shouldHideForBlockDisplay: Bool)

    public init<M: RuntimeTextModifier>(_ modifier: M) {
        self.supportsDirectTextApplication = modifier.supportsDirectTextApplication
        self._textBody = { @MainActor text, fontRegistry in
            modifier.textBody(content: text, fontRegistry: fontRegistry)
        }
    }

    public func textBody(content: SwiftUI.Text) -> SwiftUI.Text {
        _textBody(content, nil).text
    }

    public func textBody(
        content: SwiftUI.Text,
        fontRegistry: FyreFontRegistry?
    ) -> (text: SwiftUI.Text, shouldHideForBlockDisplay: Bool) {
        _textBody(content, fontRegistry)
    }
}
