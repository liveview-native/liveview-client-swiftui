import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling pasted string content.
#if os(macOS)
@available(macOS 13.0, *)
public enum PasteDestinationModifier: @unchecked Sendable {
    case pasteDestination(action: String)
}

@available(macOS 13.0, *)
extension PasteDestinationModifier: RuntimeViewModifier {
    public static var baseName: String { "pasteDestination" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "paste"
        self = .pasteDestination(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .pasteDestination(let action):
            PasteDestinationModifierBody(
                actionEvent: action,
                content: _content
            )
        }
    }
}

@available(macOS 13.0, *)
private struct PasteDestinationModifierBody<Content: View>: View {
    let actionEvent: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.pasteDestination(for: String.self) { items in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: actionEvent,
                detail: ["items": items]
            )
        }
    }
}
#endif
