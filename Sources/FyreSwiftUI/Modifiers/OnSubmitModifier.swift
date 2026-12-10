import SwiftUI
import FyreBridge

/// Modifier for handling submit actions on text fields and other inputs.
public enum OnSubmitModifier: @unchecked Sendable {
    case onSubmit(of: SubmitTriggers, action: String)
}

extension OnSubmitModifier: RuntimeViewModifier {
    public static var baseName: String { "onSubmit" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["of", "action"],
            maxUnlabeled: 0,
            modifier: "OnSubmitModifier"
        )
        let of: SubmitTriggers = try syntax.parseDefaultArgument(
            named: "of",
            default: .text,
            modifier: "OnSubmitModifier"
        )
        let action: String
        if let arg = syntax.argument(named: "action") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnSubmitModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "submit"
        }
        self = .onSubmit(of: of, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onSubmit(let of, let action):
            OnSubmitModifierBody(triggers: of, eventName: action, content: _content)
        }
    }
}

private struct OnSubmitModifierBody<Content: View>: View {
    let triggers: SubmitTriggers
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

        content.onSubmit(of: triggers) {
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: "{}")
        }
    }
}

extension SubmitTriggers: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if case .array(let elements) = syntax {
            var combined: SubmitTriggers = []
            for element in elements {
                if case .array = element { return nil }
                guard let single = Self.parseSingle(element) else { return nil }
                combined.formUnion(single)
            }
            self = combined
            return
        }

        guard let single = Self.parseSingle(syntax) else { return nil }
        self = single
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> SubmitTriggers? {
        guard let name = syntax.memberName(allowingBase: "SubmitTriggers") else {
            return nil
        }

        switch name {
        case "text":
            return .text
        case "search":
            return .search
        default:
            return nil
        }
    }
}
