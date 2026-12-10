import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for responding to world recentering events in visionOS.
#if os(visionOS)
@available(visionOS 26.0, *)
public enum OnWorldRecenterModifier: @unchecked Sendable {
    case onWorldRecenter(action: String)
}

@available(visionOS 26.0, *)
extension OnWorldRecenterModifier: RuntimeViewModifier {
    public static var baseName: String { "onWorldRecenter" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "worldRecenter"
        self = .onWorldRecenter(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onWorldRecenter(let action):
            OnWorldRecenterModifierBody(eventName: action, content: _content)
        }
    }
}

@available(visionOS 26.0, *)
private struct OnWorldRecenterModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onWorldRecenter { phase in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["phase": String(describing: phase)]
            )
        }
    }
}
#endif
