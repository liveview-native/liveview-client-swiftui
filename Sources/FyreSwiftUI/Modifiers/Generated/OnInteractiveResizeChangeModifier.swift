import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling interactive window resize events.
@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
public enum OnInteractiveResizeChangeModifier: @unchecked Sendable {
    case onInteractiveResizeChange(action: String)
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
extension OnInteractiveResizeChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onInteractiveResizeChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "interactiveResizeChange"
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

    var body: some View {
        content.onInteractiveResizeChange { isResizing in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["isResizing": isResizing]
            )
        }
    }
}
