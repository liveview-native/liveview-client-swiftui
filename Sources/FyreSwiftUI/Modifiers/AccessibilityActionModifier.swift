import SwiftUI
import FyreBridge

/// Modifier for adding accessibility actions to views.
public enum AccessibilityActionModifier: @unchecked Sendable {
    case accessibilityActionKind(SwiftUI.AccessibilityActionKind, String)
    case accessibilityActionNamed(String, String)
}

extension AccessibilityActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityAction" }

    public init(syntax: ModifierCall) throws {
        var errors: [Error] = []

        do {
            try syntax.validateArguments(allowedLabels: ["named", "perform"], maxUnlabeled: 0, modifier: "AccessibilityActionModifier")
            guard let named = syntax.argument(named: "named").flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityActionModifier", argument: "named")
            }
            let perform: String
            if let performArg = syntax.argument(named: "perform") {
                guard let name = performArg.expression.identifierName else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "AccessibilityActionModifier",
                        argument: "perform",
                        reason: "could not parse '\(performArg.expression.trimmedDescription)' as event handler name"
                    )
                }
                perform = name
            } else {
                perform = "accessibilityAction"
            }
            self = .accessibilityActionNamed(named, perform)
            return
        } catch {
            errors.append(error)
        }

        do {
            try syntax.validateArguments(allowedLabels: ["perform"], maxUnlabeled: 1, modifier: "AccessibilityActionModifier")
            let kind: SwiftUI.AccessibilityActionKind = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "actionKind", default: .default, modifier: "AccessibilityActionModifier")
            let perform: String
            if let performArg = syntax.argument(named: "perform") {
                guard let name = performArg.expression.identifierName else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "AccessibilityActionModifier",
                        argument: "perform",
                        reason: "could not parse '\(performArg.expression.trimmedDescription)' as event handler name"
                    )
                }
                perform = name
            } else {
                perform = "accessibilityAction"
            }
            self = .accessibilityActionKind(kind, perform)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "AccessibilityActionModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .accessibilityActionKind(let kind, let eventName):
            AccessibilityActionKindBody(kind: kind, eventName: eventName, content: _content)
        case .accessibilityActionNamed(let name, let eventName):
            AccessibilityActionNamedBody(name: name, eventName: eventName, content: _content)
        }
    }
}

private struct AccessibilityActionKindBody<Content: View>: View {
    let kind: SwiftUI.AccessibilityActionKind
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        content.accessibilityAction(kind) {
            guard !effectiveFrozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: "{}")
        }
    }
}

private struct AccessibilityActionNamedBody<Content: View>: View {
    let name: String
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        content.accessibilityAction(named: name) {
            guard !effectiveFrozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detail: ["name": name])
        }
    }
}
