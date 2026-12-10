import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for Apple Pencil double-tap gesture events.
public enum OnPencilDoubleTapModifier: @unchecked Sendable {
    case onPencilDoubleTap(perform: String)
}

extension OnPencilDoubleTapModifier: RuntimeViewModifier {
    public static var baseName: String { "onPencilDoubleTap" }

    public init(syntax: FunctionCallExprSyntax) throws {
        try syntax.validateArguments(allowedLabels: ["perform"], maxUnlabeled: 0, modifier: "OnPencilDoubleTapModifier")
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnPencilDoubleTapModifier",
                    argument: "perform",
                    reason: "could not parse '\(arg.expression.trimmedDescription)' as event handler name"
                )
            }
            perform = name
        } else {
            perform = "pencilDoubleTap"
        }
        self = .onPencilDoubleTap(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onPencilDoubleTap(perform: let perform):
            OnPencilDoubleTapBody(content: _content, eventName: perform)
        }
    }
}

#if os(iOS)
private struct OnPencilDoubleTapBody<Content: View>: View {
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    let content: Content
    let eventName: String

    var body: some View {
        content.onPencilDoubleTap { value in
            guard let node, let session else { return }
            let payload = PencilDoubleTapValue(value)
            let detailJSON = (try? JSONEncoder().encode(payload))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: detailJSON)
        }
    }
}

private struct PencilDoubleTapValue: Encodable {
    let hoverPose: PencilDoubleTapHoverPoseValue?

    init(_ value: PencilDoubleTapGestureValue) {
        self.hoverPose = value.hoverPose.map { PencilDoubleTapHoverPoseValue($0) }
    }
}

private struct PencilDoubleTapHoverPoseValue: Encodable {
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
private struct OnPencilDoubleTapBody<Content: View>: View {
    let content: Content
    let eventName: String

    var body: some View {
        content
    }
}
#endif
