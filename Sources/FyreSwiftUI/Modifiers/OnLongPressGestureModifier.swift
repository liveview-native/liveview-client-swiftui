import SwiftUI
import FyreBridge

/// Modifier for handling long press gestures on views.
#if !os(tvOS)
public enum OnLongPressGestureModifier: @unchecked Sendable {
    case onLongPressGesture(minimumDuration: Double, maximumDistance: CGFloat, perform: String)
}

extension OnLongPressGestureModifier: RuntimeViewModifier {
    public static var baseName: String { "onLongPressGesture" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["minimumDuration", "maximumDistance", "perform"],
            maxUnlabeled: 0,
            modifier: "OnLongPressGestureModifier"
        )

        let minimumDuration: Double
        if let durationArg = syntax.argument(named: "minimumDuration") {
            guard let parsed = Double(positiveFiniteSyntax: durationArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnLongPressGestureModifier",
                    argument: "minimumDuration",
                    reason: "minimumDuration must be finite and > 0"
                )
            }
            minimumDuration = parsed
        } else {
            minimumDuration = 0.5
        }

        let maximumDistance: CGFloat
        if let distanceArg = syntax.argument(named: "maximumDistance") {
            guard let parsed = CGFloat(positiveFiniteSyntax: distanceArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnLongPressGestureModifier",
                    argument: "maximumDistance",
                    reason: "maximumDistance must be finite and > 0"
                )
            }
            maximumDistance = parsed
        } else {
            maximumDistance = 10
        }

        let perform: String
        if let performArg = syntax.argument(named: "perform") {
            guard let name = performArg.expression.identifierName ?? String(syntax: performArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnLongPressGestureModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "longPress"
        }

        self = .onLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onLongPressGesture(let minimumDuration, let maximumDistance, let perform):
            OnLongPressGestureModifierBody(
                minimumDuration: minimumDuration.isFinite && minimumDuration > 0 ? minimumDuration : 0.5,
                maximumDistance: maximumDistance.isFinite && maximumDistance > 0 ? maximumDistance : 10,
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

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance) {
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["minimumDuration": minimumDuration]
            )
        }
    }
}
#endif
