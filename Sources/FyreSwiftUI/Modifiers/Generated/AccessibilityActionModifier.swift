import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for adding accessibility actions to views.
public enum AccessibilityActionModifier: @unchecked Sendable {
    case accessibilityActionKind(SwiftUI.AccessibilityActionKind, String)
    case accessibilityActionNamed(String, String)
}

extension AccessibilityActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityAction" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        do {
            guard let named = syntax.argument(named: "named").flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityActionModifier", argument: "named")
            }
            let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "accessibilityAction"
            self = .accessibilityActionNamed(named, perform)
            return
        } catch {
            errors.append(error)
        }

        do {
            let kind: SwiftUI.AccessibilityActionKind = (syntax.arguments.first?.label == nil ? syntax.arguments.first : nil).flatMap({ SwiftUI.AccessibilityActionKind(syntax: $0.expression) }) ?? .default
            let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "accessibilityAction"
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

    var body: some View {
        content.accessibilityAction(kind) {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}

private struct AccessibilityActionNamedBody<Content: View>: View {
    let name: String
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.accessibilityAction(named: name) {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detail: ["name": name])
        }
    }
}
