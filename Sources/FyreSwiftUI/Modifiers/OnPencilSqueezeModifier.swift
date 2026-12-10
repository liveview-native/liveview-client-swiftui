import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for Apple Pencil squeeze gesture events.
public enum OnPencilSqueezeModifier: @unchecked Sendable {
    case onPencilSqueeze(perform: String)
}

extension OnPencilSqueezeModifier: RuntimeViewModifier {
    public static var baseName: String { "onPencilSqueeze" }

    public init(syntax: FunctionCallExprSyntax) throws {
        try syntax.validateArguments(allowedLabels: ["perform"], maxUnlabeled: 0, modifier: "OnPencilSqueezeModifier")
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnPencilSqueezeModifier",
                    argument: "perform",
                    reason: "could not parse '\(arg.expression.trimmedDescription)' as event handler name"
                )
            }
            perform = name
        } else {
            perform = "pencilSqueeze"
        }
        self = .onPencilSqueeze(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onPencilSqueeze(perform: let perform):
            OnPencilSqueezeBody(content: _content, eventName: perform)
        }
    }
}

#if os(iOS)
private struct OnPencilSqueezeBody<Content: View>: View {
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    let content: Content
    let eventName: String

    var body: some View {
        content.onPencilSqueeze { phase in
            guard let node, let session else { return }
            let payload = PencilSqueezeGesturePhaseValue(phase)
            let detailJSON = (try? JSONEncoder().encode(payload))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: detailJSON)
        }
    }
}

private struct PencilSqueezeGesturePhaseValue: Encodable {
    let phase: String
    let hoverPose: PencilHoverPoseValue?

    init(_ gesturePhase: PencilSqueezeGesturePhase) {
        switch gesturePhase {
        case .active(let value):
            self.phase = "active"
            self.hoverPose = value.hoverPose.map { PencilHoverPoseValue($0) }
        case .ended(let value):
            self.phase = "ended"
            self.hoverPose = value.hoverPose.map { PencilHoverPoseValue($0) }
        case .failed:
            self.phase = "failed"
            self.hoverPose = nil
        }
    }
}

private struct PencilHoverPoseValue: Encodable {
    let location: [String: Double]
    let anchor: [String: Double]
    let zDistance: Double?
    let altitude: Double
    let azimuth: Double
    let roll: Double

    init(_ pose: PencilHoverPose) {
        self.location = ["x": Double(pose.location.x), "y": Double(pose.location.y)]
        self.anchor = ["x": Double(pose.anchor.x), "y": Double(pose.anchor.y)]
        self.zDistance = Double(pose.zDistance)
        self.altitude = pose.altitude.radians
        self.azimuth = pose.azimuth.radians
        self.roll = pose.roll.radians
    }
}
#else
private struct OnPencilSqueezeBody<Content: View>: View {
    let content: Content
    let eventName: String

    var body: some View {
        content
    }
}
#endif
