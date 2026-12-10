import SwiftUI
import SwiftSyntax
import FyreBridge

/// The geometry property to observe for `onGeometryChange` modifier.
public enum GeometryProperty: String, Sendable {
    case size
    case frame
    case safeAreaInsets
}

/// Modifier for tracking geometry changes and dispatching custom events via `FyreTabSession`.
public enum OnGeometryChangeModifier: @unchecked Sendable {
    case onGeometryChange(for: GeometryProperty, action: String)
}

extension OnGeometryChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onGeometryChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let propertyName = syntax.argument(named: "for").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }),
              let property = GeometryProperty(rawValue: propertyName) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnGeometryChangeModifier", argument: "for")
        }

        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "geometryChange"
        self = .onGeometryChange(for: property, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onGeometryChange(let property, let action):
            OnGeometryChangeModifierBody(property: property, eventName: action, content: _content)
        }
    }
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
private struct OnGeometryChangeModifierBody<Content: View>: View {
    let property: GeometryProperty
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        switch property {
        case .size:
            content.onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newValue in
                guard let node, let session else { return }
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "width": Double(newValue.width),
                        "height": Double(newValue.height)
                    ]
                )
            }
        case .frame:
            content.onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newValue in
                guard let node, let session else { return }
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "x": Double(newValue.origin.x),
                        "y": Double(newValue.origin.y),
                        "width": Double(newValue.width),
                        "height": Double(newValue.height)
                    ]
                )
            }
        case .safeAreaInsets:
            content.onGeometryChange(for: EdgeInsets.self) { proxy in
                proxy.safeAreaInsets
            } action: { newValue in
                guard let node, let session else { return }
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "top": Double(newValue.top),
                        "leading": Double(newValue.leading),
                        "bottom": Double(newValue.bottom),
                        "trailing": Double(newValue.trailing)
                    ]
                )
            }
        }
    }
}
