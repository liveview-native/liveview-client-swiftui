import SwiftSyntax
import SwiftUI

/// Protocol for modifiers that can be applied directly to `SwiftUI.Text` (not just `View`).
@MainActor
public protocol RuntimeTextModifier {
    /// The base name of the modifier function (e.g., `"bold"`, `"italic"`).
    static var baseName: String { get }

    /// Initialize from modifier call syntax.
    init(syntax: FunctionCallExprSyntax) throws

    /// Apply the modifier to `Text` content.
    func textBody(content: SwiftUI.Text) -> SwiftUI.Text
}

/// Type-erased wrapper for `RuntimeTextModifier`.
@MainActor
public struct AnyRuntimeTextModifier: @unchecked Sendable {
    private let _textBody: @MainActor (SwiftUI.Text) -> SwiftUI.Text

    public init<M: RuntimeTextModifier>(_ modifier: M) {
        self._textBody = { @MainActor text in
            modifier.textBody(content: text)
        }
    }

    public func textBody(content: SwiftUI.Text) -> SwiftUI.Text {
        _textBody(content)
    }
}
