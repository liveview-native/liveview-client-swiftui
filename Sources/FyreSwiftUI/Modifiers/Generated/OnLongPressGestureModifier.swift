import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling long press gestures on views.
#if !os(tvOS)
public enum OnLongPressGestureModifier: @unchecked Sendable {
    case onLongPressGesture(minimumDuration: Double, maximumDistance: CGFloat, perform: String)
}

extension OnLongPressGestureModifier: RuntimeViewModifier {
    public static var baseName: String { "onLongPressGesture" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let minimumDuration = syntax.argument(named: "minimumDuration").flatMap({ Double(syntax: $0.expression) }) ?? 0.5
        let maximumDistance = syntax.argument(named: "maximumDistance").flatMap({ CGFloat(syntax: $0.expression) }) ?? 10
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "longPress"
        self = .onLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onLongPressGesture(let minimumDuration, let maximumDistance, let perform):
            OnLongPressGestureModifierBody(
                minimumDuration: minimumDuration,
                maximumDistance: maximumDistance,
                eventName: perform,
                content: _content
            )
        }
    }
}

private struct OnLongPressGestureModifierBody<Content: View>: View {
    let minimumDuration: Double
    let maximumDistance: CGFloat
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node
    @Environment(FyreTabSession.self) private var session

    var body: some View {
        content.onLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance) {
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["minimumDuration": minimumDuration]
            )
        }
    }
}
#endif
