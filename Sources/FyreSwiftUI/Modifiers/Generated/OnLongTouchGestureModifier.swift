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
        let minimumDuration = syntax.argument(named: "minimumDuration").flatMap({ Double(syntax: $0.expression) }) ?? 0.5
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "longTouch"
        let onTouchingChanged = syntax.argument(named: "onTouchingChanged").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
        self = .onLongTouchGesture(minimumDuration: minimumDuration, perform: perform, onTouchingChanged: onTouchingChanged)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onLongTouchGesture(let minimumDuration, let perform, let onTouchingChanged):
            OnLongTouchGestureModifierBody(
                minimumDuration: minimumDuration,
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

    @Environment(FyreNode.self) private var node
    @Environment(FyreTabSession.self) private var session

    var body: some View {
        content.onLongTouchGesture(minimumDuration: minimumDuration) {
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["minimumDuration": minimumDuration]
            )
        } onTouchingChanged: { isTouching in
            if let touchingChangedEventName {
                session.dispatchCustomEvent(
                    node.id,
                    name: touchingChangedEventName,
                    detail: ["isTouching": isTouching]
                )
            }
        }
    }
}
#endif
