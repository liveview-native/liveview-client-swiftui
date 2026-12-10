import SwiftUI
import SwiftSyntax
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for handling dropped string content.
#if os(iOS) || os(macOS)
public enum DropDestinationModifier: @unchecked Sendable {
    case dropDestination(action: String, isTargeted: String?)
}

extension DropDestinationModifier: RuntimeViewModifier {
    public static var baseName: String { "dropDestination" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "drop"
        let isTargeted = syntax.argument(named: "isTargeted")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
        self = .dropDestination(action: action, isTargeted: isTargeted)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .dropDestination(let action, let isTargeted):
            DropDestinationModifierBody(
                actionEvent: action,
                isTargetedEvent: isTargeted,
                content: _content
            )
        }
    }
}

private struct DropDestinationModifierBody<Content: View>: View {
    let actionEvent: String
    let isTargetedEvent: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.dropDestination(for: String.self) { items, location in
            guard let node, let session else { return false }
            session.dispatchCustomEvent(
                node.id,
                name: actionEvent,
                detail: [
                    "items": items,
                    "location": ["x": Double(location.x), "y": Double(location.y)]
                ]
            )
            return true
        } isTargeted: { targeted in
            guard let isTargetedEvent, let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: isTargetedEvent,
                detail: ["isTargeted": targeted]
            )
        }
    }
}
#endif
