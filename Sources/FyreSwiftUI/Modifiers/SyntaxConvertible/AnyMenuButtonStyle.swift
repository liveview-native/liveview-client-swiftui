#if os(macOS)
import SwiftUI
import SwiftSyntax

/// A type-erased wrapper for MenuButtonStyle that can be parsed from syntax.
/// Note: MenuButtonStyle is deprecated in macOS 12.3+ but still available for compatibility.
@available(macOS, deprecated: 12.3, message: "Use Menu with menuStyle instead")
public struct AnyMenuButtonStyle: Sendable, SyntaxConvertible {
    enum Style: Sendable {
        case `default`
        case borderlessButton
        case borderlessPullDown
        case pullDown
    }

    let style: Style

    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else { return nil }

        switch memberAccess.declName.baseName.text {
        case "automatic", "default":
            self.style = .default
        case "borderlessButton":
            self.style = .borderlessButton
        case "borderlessPullDown":
            self.style = .borderlessPullDown
        case "pullDown":
            self.style = .pullDown
        default:
            return nil
        }
    }

    @MainActor
    @ViewBuilder
    public func apply<Content: View>(to content: Content) -> some View {
        switch style {
        case .default:
            content.menuButtonStyle(DefaultMenuButtonStyle())
        case .borderlessButton:
            content.menuButtonStyle(BorderlessButtonMenuButtonStyle())
        case .borderlessPullDown:
            content.menuButtonStyle(BorderlessPullDownMenuButtonStyle())
        case .pullDown:
            content.menuButtonStyle(PullDownMenuButtonStyle())
        }
    }
}
#endif
