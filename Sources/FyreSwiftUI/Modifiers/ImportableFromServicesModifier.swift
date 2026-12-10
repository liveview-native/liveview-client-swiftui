import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["action"], maxUnlabeled: 0, modifier: "ImportableFromServicesModifier")
        let action: String
        if let actionArg = syntax.argument(named: "action") {
            guard let name = actionArg.expression.identifierName else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ImportableFromServicesModifier",
                    argument: "action",
                    reason: "expected event handler identifier"
                )
            }
            action = name
        } else {
            action = "serviceImport"
        }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        content.importableFromServices(for: String.self) { items in
            guard !effectiveFrozen, let activeNode, let activeSession else { return false }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: actionEvent,
                detail: ["items": items]
            )
            return true
        }
    }
}
#endif
