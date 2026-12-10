import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling continuous hover state changes on views with location information.
/// Reports hover state via `FyreTabSession.setHover` and dispatches a custom event with phase and location.
#if os(iOS) || os(macOS) || os(tvOS) || os(visionOS)
@available(iOS 16.0, macOS 13.0, tvOS 16.0, visionOS 1.0, *)
public enum OnContinuousHoverModifier: @unchecked Sendable {
    case onContinuousHover(perform: String)
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, visionOS 1.0, *)
extension OnContinuousHoverModifier: RuntimeViewModifier {
    public static var baseName: String { "onContinuousHover" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
            ?? "continuousHover"
        self = .onContinuousHover(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onContinuousHover(let perform):
            OnContinuousHoverModifierBody(eventName: perform, content: _content)
        }
    }
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, visionOS 1.0, *)
private struct OnContinuousHoverModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onContinuousHover { phase in
            guard let node, let session else { return }
            switch phase {
            case .active(let location):
                session.setHover(node.id, isHovering: true)
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "phase": "active",
                        "location": ["x": Double(location.x), "y": Double(location.y)]
                    ]
                )
            case .ended:
                session.setHover(node.id, isHovering: false)
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "phase": "ended",
                        "location": NSNull()
                    ]
                )
            @unknown default:
                session.setHover(node.id, isHovering: false)
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "phase": "unknown",
                        "location": NSNull()
                    ]
                )
            }
        }
    }
}
#endif
