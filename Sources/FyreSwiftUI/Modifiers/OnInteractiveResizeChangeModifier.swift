import SwiftUI
import FyreBridge

/// Modifier for handling interactive window resize events.
@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
public enum OnInteractiveResizeChangeModifier: @unchecked Sendable {
    case onInteractiveResizeChange(action: String)
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
extension OnInteractiveResizeChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onInteractiveResizeChange" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["action"],
            maxUnlabeled: 0,
            modifier: "OnInteractiveResizeChangeModifier"
        )
        let action: String
        if let arg = syntax.argument(named: "action") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnInteractiveResizeChangeModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "interactiveResizeChange"
        }
        self = .onInteractiveResizeChange(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onInteractiveResizeChange(let action):
            OnInteractiveResizeChangeModifierBody(eventName: action, content: _content)
        }
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
private struct OnInteractiveResizeChangeModifierBody<Content: View>: View {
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

        content.onInteractiveResizeChange { isResizing in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["isResizing": isResizing]
            )
        }
    }
}
