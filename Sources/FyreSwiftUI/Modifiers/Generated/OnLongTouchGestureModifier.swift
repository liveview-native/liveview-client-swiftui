import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling long touch gestures on tvOS.
#if os(tvOS)
public enum OnLongTouchGestureModifier: @unchecked Sendable {
    case onLongTouchGesture(minimumDuration: Double, perform: String, onTouchingChanged: String?)
}

extension OnLongTouchGestureModifier: RuntimeViewModifier {
    public static var baseName: String { "onLongTouchGesture" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let rawDuration = syntax.argument(named: "minimumDuration").flatMap({ Double(syntax: $0.expression) }) ?? 0.5
        let minimumDuration = rawDuration.isFinite ? max(0, rawDuration) : 0.5
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "longTouch"
        let onTouchingChanged = syntax.argument(named: "onTouchingChanged").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
        self = .onLongTouchGesture(minimumDuration: minimumDuration, perform: perform, onTouchingChanged: onTouchingChanged)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onLongTouchGesture(let minimumDuration, let perform, let onTouchingChanged):
            OnLongTouchGestureModifierBody(
                minimumDuration: minimumDuration.isFinite ? max(0, minimumDuration) : 0.5,
                eventName: perform,
                touchingChangedEventName: onTouchingChanged,
                content: _content
            )
        }
    }
}

private struct OnLongTouchGestureModifierBody<Content: View>: View {
    let minimumDuration: Double
    let eventName: String
    let touchingChangedEventName: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onLongTouchGesture(minimumDuration: minimumDuration) {
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["minimumDuration": minimumDuration]
            )
        } onTouchingChanged: { isTouching in
            guard let touchingChangedEventName, let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: touchingChangedEventName,
                detail: ["isTouching": isTouching]
            )
        }
    }
}
#endif
