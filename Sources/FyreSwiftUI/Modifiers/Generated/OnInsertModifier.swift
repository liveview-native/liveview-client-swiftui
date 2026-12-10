import SwiftUI
import SwiftSyntax
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for handling insert actions on dynamic view content (e.g., `ForEach`).
/// Dispatches a custom event with the insertion index and item provider count.
public enum OnInsertModifier: @unchecked Sendable {
    case onInsert(of: [String], perform: String)
}

extension OnInsertModifier: RuntimeViewModifier {
    public static var baseName: String { "onInsert" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let ofArg = syntax.argument(named: "of"),
              let typeIdentifiers = [String](syntax: ofArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnInsertModifier", argument: "of")
        }

        let perform = syntax.argument(named: "perform")
            .flatMap { $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text } ?? "insert"

        self = .onInsert(of: typeIdentifiers, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onInsert(let typeIdentifiers, let perform):
            OnInsertModifierBody(
                typeIdentifiers: typeIdentifiers,
                eventName: perform,
                content: _content
            )
        }
    }
}

/// Helper view that creates a `ForEach` with `onInsert` support.
private struct OnInsertModifierBody<Content: View>: View {
    let typeIdentifiers: [String]
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let node {
            ForEach(node.nonTemplateChildren()) { child in
                NodeView(node: child)
            }
            .onInsert(of: typeIdentifiers) { index, providers in
                guard let session else { return }
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "index": index,
                        "providerCount": providers.count
                    ]
                )
            }
        } else {
            content
        }
    }
}
