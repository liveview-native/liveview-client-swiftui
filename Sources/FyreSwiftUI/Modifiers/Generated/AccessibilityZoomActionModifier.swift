import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling accessibility zoom actions.
public enum AccessibilityZoomActionModifier: @unchecked Sendable {
    case accessibilityZoomAction(String)
}

extension AccessibilityZoomActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityZoomAction" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []
        do {
            let handler = (syntax.arguments.count > 0 ? syntax.arguments[0] : nil).flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "accessibilityZoom"
            self = .accessibilityZoomAction(handler)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "AccessibilityZoomActionModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .accessibilityZoomAction(let handler):
            AccessibilityZoomActionBody(content: _content, eventName: handler)
        }
    }
}

private struct AccessibilityZoomActionBody<Content: View>: View {
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    let content: Content
    let eventName: String

    var body: some View {
        content.accessibilityZoomAction { action in
            guard let node, let session else { return }
            let directionValue: String
            switch action.direction {
            case .zoomIn:
                directionValue = "zoomIn"
            case .zoomOut:
                directionValue = "zoomOut"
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
