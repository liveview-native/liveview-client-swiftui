import Foundation
import SwiftUI
import FyreBridge

/// Modifier for Apple Pencil double-tap gesture events.
public enum OnPencilDoubleTapModifier: @unchecked Sendable {
    case onPencilDoubleTap(perform: String)
}

extension OnPencilDoubleTapModifier: RuntimeViewModifier {
    public static var baseName: String { "onPencilDoubleTap" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["perform"], maxUnlabeled: 0, modifier: "OnPencilDoubleTapModifier")
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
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
@MainActor
private enum OnPencilDoubleTapCodec {
    static let jsonEncoder = JSONEncoder()
}

private struct OnPencilDoubleTapBody<Content: View>: View {
    @MainActor
    private static var jsonEncoder: JSONEncoder { OnPencilDoubleTapCodec.jsonEncoder }

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    let content: Content
    let eventName: String

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onPencilDoubleTap { value in
            guard !frozen, let activeNode, let activeSession else { return }
            let payload = PencilDoubleTapValue(value)
            let detailJSON = (try? Self.jsonEncoder.encode(payload))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: detailJSON)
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

    private static func finite(_ value: Double) -> Double {
        value.isFinite ? value : 0
    }

    init(_ pose: PencilHoverPose) {
        self.location = [
            "x": Self.finite(Double(pose.location.x)),
            "y": Self.finite(Double(pose.location.y))
        ]
        self.anchor = [
            "x": Self.finite(Double(pose.anchor.x)),
            "y": Self.finite(Double(pose.anchor.y))
        ]
        self.zDistance = Self.finite(Double(pose.zDistance))
        self.altitude = Self.finite(pose.altitude.radians)
        self.azimuth = Self.finite(pose.azimuth.radians)
        self.roll = Self.finite(pose.roll.radians)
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
