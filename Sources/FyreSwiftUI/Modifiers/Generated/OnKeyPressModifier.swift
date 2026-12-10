import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling key press events on focusable views.
#if os(iOS) || os(macOS)
@available(iOS 17.0, macOS 14.0, *)
public enum OnKeyPressModifier: @unchecked Sendable {
    case onKeyPress(key: KeyEquivalent, action: String)
}

@available(iOS 17.0, macOS 14.0, *)
extension OnKeyPressModifier: RuntimeViewModifier {
    public static var baseName: String { "onKeyPress" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let firstArg = syntax.arguments.first,
              let key = KeyEquivalent(syntax: firstArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnKeyPressModifier", argument: "key")
        }

        let action = syntax.argument(named: "action")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "keyPress"

        self = .onKeyPress(key: key, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onKeyPress(let key, let action):
            OnKeyPressModifierBody(key: key, eventName: action, content: _content)
        }
    }
}

@available(iOS 17.0, macOS 14.0, *)
private struct OnKeyPressModifierBody<Content: View>: View {
    let key: KeyEquivalent
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onKeyPress(key) {
            guard let node, let session else { return .ignored }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["key": keyDescription]
            )
            return .handled
        }
    }

    private var keyDescription: String {
        switch key {
        case .return: return "return"
        case .tab: return "tab"
        case .space: return "space"
        case .clear: return "clear"
        case .delete: return "delete"
        case .deleteForward: return "deleteForward"
        case .upArrow: return "upArrow"
        case .downArrow: return "downArrow"
        case .leftArrow: return "leftArrow"
        case .rightArrow: return "rightArrow"
        case .pageUp: return "pageUp"
        case .pageDown: return "pageDown"
        case .home: return "home"
        case .end: return "end"
        case .escape: return "escape"
        default: return String(key.character)
        }
    }
}
#endif
