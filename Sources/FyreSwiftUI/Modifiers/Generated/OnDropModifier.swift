import SwiftUI
import SwiftSyntax
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for handling dropped content using the `onDrop` API with `UTType` arrays.
#if os(iOS) || os(macOS)
public enum OnDropModifier: @unchecked Sendable {
    case onDrop(of: [UTType], isTargeted: String?, perform: String)
}

extension OnDropModifier: RuntimeViewModifier {
    public static var baseName: String { "onDrop" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let supportedTypes = syntax.argument(named: "of").flatMap({ [UTType](syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnDropModifier", argument: "of")
        }
        let isTargeted = syntax.argument(named: "isTargeted")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
        let perform = syntax.argument(named: "perform")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "drop"
        self = .onDrop(of: supportedTypes, isTargeted: isTargeted, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onDrop(let supportedTypes, let isTargeted, let perform):
            OnDropModifierBody(
                supportedTypes: supportedTypes,
                performEvent: perform,
                isTargetedEvent: isTargeted,
                content: _content
            )
        }
    }
}

private struct OnDropModifierBody<Content: View>: View {
    let supportedTypes: [UTType]
    let performEvent: String
    let isTargetedEvent: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    @State private var isTargeted = false

    var body: some View {
        content.onDrop(of: supportedTypes, isTargeted: isTargetedBinding) { providers, location in
            guard let node, let session else { return false }
            session.dispatchCustomEvent(
                node.id,
                name: performEvent,
                detail: [
                    "location": ["x": Double(location.x), "y": Double(location.y)],
                    "providerCount": providers.count
                ]
            )
            return true
        }
    }

    private var isTargetedBinding: Binding<Bool>? {
        guard isTargetedEvent != nil else { return nil }
        return Binding(
            get: { isTargeted },
            set: { newValue in
                isTargeted = newValue
                guard let isTargetedEvent, let node, let session else { return }
                session.dispatchCustomEvent(
                    node.id,
                    name: isTargetedEvent,
                    detail: ["isTargeted": newValue]
                )
            }
        )
    }
}
#endif
