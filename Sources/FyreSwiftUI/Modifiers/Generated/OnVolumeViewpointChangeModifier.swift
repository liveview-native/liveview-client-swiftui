#if os(visionOS)
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for responding to changes in the viewpoint of a volume.
@available(visionOS 2.0, *)
@MainActor
public enum OnVolumeViewpointChangeModifier: @unchecked Sendable {
    case onVolumeViewpointChange(updateStrategy: VolumeViewpointUpdateStrategy, initial: Bool, action: String)
}

@available(visionOS 2.0, *)
extension OnVolumeViewpointChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onVolumeViewpointChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let updateStrategy: VolumeViewpointUpdateStrategy = syntax.argument(named: "updateStrategy").flatMap({ VolumeViewpointUpdateStrategy(syntax: $0.expression) }) ?? .supported
        let initial: Bool = syntax.argument(named: "initial").flatMap({ Bool(syntax: $0.expression) }) ?? true

        let action: String
        if let namedAction = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) {
            action = namedAction
        } else if let lastArg = syntax.arguments.last,
                  lastArg.label == nil,
                  let actionName = lastArg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text {
            action = actionName
        } else {
            action = "volumeViewpointChange"
        }

        self = .onVolumeViewpointChange(updateStrategy: updateStrategy, initial: initial, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onVolumeViewpointChange(let updateStrategy, let initial, let action):
            OnVolumeViewpointChangeModifierBody(updateStrategy: updateStrategy, initial: initial, eventName: action, content: _content)
        }
    }
}

@available(visionOS 2.0, *)
private struct OnVolumeViewpointChangeModifierBody<Content: View>: View {
    let updateStrategy: VolumeViewpointUpdateStrategy
    let initial: Bool
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onVolumeViewpointChange(updateStrategy: updateStrategy, initial: initial) { oldValue, newValue in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "oldValue": [
                        "position": ["x": oldValue.position.x, "y": oldValue.position.y, "z": oldValue.position.z],
                        "rotation": [
                            "angle": oldValue.rotation.angle.radians,
                            "axis": ["x": oldValue.rotation.axis.x, "y": oldValue.rotation.axis.y, "z": oldValue.rotation.axis.z]
                        ]
                    ],
                    "newValue": [
                        "position": ["x": newValue.position.x, "y": newValue.position.y, "z": newValue.position.z],
                        "rotation": [
                            "angle": newValue.rotation.angle.radians,
                            "axis": ["x": newValue.rotation.axis.x, "y": newValue.rotation.axis.y, "z": newValue.rotation.axis.z]
                        ]
                    ]
                ]
            )
        }
    }
}
#endif
