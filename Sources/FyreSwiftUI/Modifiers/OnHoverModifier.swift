import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling hover state changes on views.
/// Reports hover transitions to `FyreTabSession.setHover` and optionally dispatches a named custom event.
public enum OnHoverModifier: @unchecked Sendable {
    case onHover(perform: String?)
}

extension OnHoverModifier: RuntimeViewModifier {
    public static var baseName: String { "onHover" }

    public init(syntax: FunctionCallExprSyntax) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        let perform = syntax.argument(named: "perform")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
            ?? syntax.argument(named: "perform").flatMap({ String(syntax: $0.expression) })
        self = .onHover(perform: perform)
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "OnHoverModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        switch self {
        case .onHover(let perform):
            OnHoverModifierBody(eventName: perform, content: _content)
        }
        #else
        _content
        #endif
    }
}

#if os(iOS) || os(macOS) || os(visionOS)
/// Helper view that reports hover state via `FyreTabSession` and dispatches a custom event if named.
private struct OnHoverModifierBody<Content: View>: View {
    let eventName: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onHover { isHovering in
            guard let node, let session else { return }
            session.setHover(node.id, isHovering: isHovering)
            if let eventName {
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: ["isHovering": isHovering]
                )
            }
        }
    }
}
#endif
