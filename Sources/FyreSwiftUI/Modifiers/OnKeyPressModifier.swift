import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["action"],
            maxUnlabeled: 1,
            modifier: "OnKeyPressModifier"
        )
        guard let firstArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnKeyPressModifier", argument: "key")
        }
        guard let key = KeyEquivalent(syntax: firstArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OnKeyPressModifier",
                argument: "key",
                reason: "could not parse '\(firstArg.expression.boundedDescription())' as KeyEquivalent"
            )
        }

        let action: String
        if let arg = syntax.argument(named: "action") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnKeyPressModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "keyPress"
        }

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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onKeyPress(key) {
            guard !frozen, let activeNode, let activeSession else { return .ignored }
            activeSession.dispatchCustomEvent(
                activeNode.id,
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
