import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling move commands (macOS and tvOS only).
#if os(macOS) || os(tvOS)
public enum OnMoveCommandModifier: @unchecked Sendable {
    case onMoveCommand(perform: String)
}

extension OnMoveCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onMoveCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "moveCommand"
        self = .onMoveCommand(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onMoveCommand(let perform):
            OnMoveCommandModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnMoveCommandModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onMoveCommand { direction in
            guard let node, let session else { return }
            let directionString: String
            switch direction {
            case .up: directionString = "up"
            case .down: directionString = "down"
            case .left: directionString = "left"
            case .right: directionString = "right"
            @unknown default: directionString = "unknown"
            }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["direction": directionString]
            )
        }
    }
}
#endif
