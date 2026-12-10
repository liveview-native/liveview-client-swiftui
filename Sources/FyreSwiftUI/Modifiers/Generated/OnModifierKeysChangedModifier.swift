import SwiftUI
import SwiftSyntax
import FyreBridge

#if os(macOS)
/// Modifier for handling modifier key changes (Command, Option, Shift, Control) on macOS 15+.
public enum OnModifierKeysChangedModifier: @unchecked Sendable {
    case onModifierKeysChanged(mask: SwiftUICore.EventModifiers, initial: Bool, action: String)
}

extension OnModifierKeysChangedModifier: RuntimeViewModifier {
    public static var baseName: String { "onModifierKeysChanged" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let mask: SwiftUICore.EventModifiers = syntax.argument(named: "mask").flatMap({ SwiftUICore.EventModifiers(syntax: $0.expression) }) ?? .all
        let initial: Bool = syntax.argument(named: "initial").flatMap({ Bool(syntax: $0.expression) }) ?? true
        let action: String
        if let actionArg = syntax.argument(named: "action") {
            action = actionArg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text ?? "modifierKeysChanged"
        } else if syntax.arguments.count > 2,
                  let lastArg = syntax.arguments.last,
                  lastArg.label == nil,
                  let ref = lastArg.expression.as(DeclReferenceExprSyntax.self) {
            action = ref.baseName.text
        } else {
            action = "modifierKeysChanged"
        }
        self = .onModifierKeysChanged(mask: mask, initial: initial, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onModifierKeysChanged(let mask, let initial, let action):
            OnModifierKeysChangedModifierBody(mask: mask, initial: initial, eventName: action, content: _content)
        }
    }
}

private struct OnModifierKeysChangedModifierBody<Content: View>: View {
    let mask: SwiftUICore.EventModifiers
    let initial: Bool
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onModifierKeysChanged(mask: mask, initial: initial) { old, new in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "old": eventModifierNames(old),
                    "new": eventModifierNames(new)
                ]
            )
        }
    }

    private func eventModifierNames(_ modifiers: SwiftUICore.EventModifiers) -> [String] {
        var names: [String] = []
        if modifiers.contains(.capsLock) { names.append("capsLock") }
        if modifiers.contains(.shift) { names.append("shift") }
        if modifiers.contains(.control) { names.append("control") }
        if modifiers.contains(.option) { names.append("option") }
        if modifiers.contains(.command) { names.append("command") }
        if modifiers.contains(.numericPad) { names.append("numericPad") }
        if modifiers.contains(.function) { names.append("function") }
        return names
    }
}
#endif
