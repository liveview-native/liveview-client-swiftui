import SwiftUI
import FyreBridge

/// Modifier for accessibility adjustable actions.
public enum AccessibilityAdjustableActionModifier: @unchecked Sendable {
    case accessibilityAdjustableAction(String)
}

extension AccessibilityAdjustableActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityAdjustableAction" }

    public init(syntax: ModifierCall) throws {
        var errors: [Error] = []
        do {
            guard let handler = syntax.unlabeledArgument(at: 0)?.expression.identifierName else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityAdjustableActionModifier", argument: "handler")
            }
            self = .accessibilityAdjustableAction(handler)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "AccessibilityAdjustableActionModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .accessibilityAdjustableAction(let handler):
            AccessibilityAdjustableActionBody(content: _content, eventName: handler)
        }
    }
}

private struct AccessibilityAdjustableActionBody<Content: View>: View {
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    let content: Content
    let eventName: String

    var body: some View {
        content.accessibilityAdjustableAction { direction in
            guard let node, let session else { return }
            let directionValue: String
            switch direction {
            case .increment:
                directionValue = "increment"
            case .decrement:
                directionValue = "decrement"
            @unknown default:
                directionValue = "unknown"
            }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detailJSON: "\"\(directionValue)\""
            )
        }
    }
}
