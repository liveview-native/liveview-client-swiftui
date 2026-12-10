import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["action"],
            maxUnlabeled: 0,
            modifier: "OnWorldRecenterModifier"
        )
        let action: String
        if let arg = syntax.argument(named: "action") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnWorldRecenterModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "worldRecenter"
        }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onWorldRecenter { phase in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["phase": String(describing: phase)]
            )
        }
    }
}
#endif
