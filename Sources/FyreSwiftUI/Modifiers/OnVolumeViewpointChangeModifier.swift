#if os(visionOS)
import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["updateStrategy", "initial", "action"],
            maxUnlabeled: 1,
            modifier: "OnVolumeViewpointChangeModifier"
        )
        let updateStrategy: VolumeViewpointUpdateStrategy = try syntax.parseDefaultArgument(
            named: "updateStrategy",
            default: .supported,
            modifier: "OnVolumeViewpointChangeModifier"
        )
        let initial: Bool = try syntax.parseDefaultArgument(
            named: "initial",
            default: true,
            modifier: "OnVolumeViewpointChangeModifier"
        )

        let namedAction = syntax.argument(named: "action")
        let unlabeledAction = syntax.unlabeledArgument(at: 0)
        if namedAction != nil && unlabeledAction != nil {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OnVolumeViewpointChangeModifier",
                argument: "action",
                reason: "action cannot be provided both positionally and by label"
            )
        }

        let action: String
        if let arg = namedAction ?? unlabeledAction {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnVolumeViewpointChangeModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onVolumeViewpointChange(updateStrategy: updateStrategy, initial: initial) { oldValue, newValue in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: [
                    "oldValue": [
                        "squareAzimuth": "\(oldValue.squareAzimuth)",
                        "description": oldValue.debugDescription
                    ],
                    "newValue": [
                        "squareAzimuth": "\(newValue.squareAzimuth)",
                        "description": newValue.debugDescription
                    ]
                ]
            )
        }
    }
}
#endif
