import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling content imported from macOS Services menu.
#if os(macOS)
@available(macOS 13.0, *)
public enum ImportableFromServicesModifier: @unchecked Sendable {
    case importableFromServices(action: String)
}

@available(macOS 13.0, *)
extension ImportableFromServicesModifier: RuntimeViewModifier {
    public static var baseName: String { "importableFromServices" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "serviceImport"
        self = .importableFromServices(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .importableFromServices(let action):
            ImportableFromServicesModifierBody(
                actionEvent: action,
                content: _content
            )
        }
    }
}

@available(macOS 13.0, *)
private struct ImportableFromServicesModifierBody<Content: View>: View {
    let actionEvent: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.importableFromServices(for: String.self) { items in
            guard let node, let session else { return false }
            session.dispatchCustomEvent(
                node.id,
                name: actionEvent,
                detail: ["items": items]
            )
            return true
        }
    }
}
#endif
