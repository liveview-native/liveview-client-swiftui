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
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "AccessibilityZoomActionModifier")
        let handler: String
        if let arg = syntax.unlabeledArgument(at: 0) {
            guard let name = arg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "AccessibilityZoomActionModifier",
                    argument: "handler",
                    reason: "could not parse '\(arg.expression.trimmedDescription)' as event handler name"
                )
            }
            handler = name
        } else {
            handler = "accessibilityZoom"
        }
        self = .accessibilityZoomAction(handler)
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
