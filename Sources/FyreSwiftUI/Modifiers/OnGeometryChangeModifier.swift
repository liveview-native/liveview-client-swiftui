import SwiftUI
import FyreBridge

/// The geometry property to observe for `onGeometryChange` modifier.
public enum GeometryProperty: String, Sendable {
    case size
    case frame
    case origin
    case safeAreaInsets
}

/// Modifier for tracking geometry changes and dispatching custom events via `FyreTabSession`.
public enum OnGeometryChangeModifier: @unchecked Sendable {
    case onGeometryChange(for: GeometryProperty, action: String)
}

extension OnGeometryChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onGeometryChange" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["for", "action"],
            maxUnlabeled: 0,
            modifier: "OnGeometryChangeModifier"
        )

        guard let forArg = syntax.argument(named: "for") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnGeometryChangeModifier", argument: "for")
        }

        let propertyName = forArg.expression.memberName(allowingBase: "GeometryProperty")
            ?? forArg.expression.identifierName
            ?? String(syntax: forArg.expression)
        guard let propertyName, let property = GeometryProperty(rawValue: propertyName) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OnGeometryChangeModifier",
                argument: "for",
                reason: "expected .size, .frame, .origin, or .safeAreaInsets"
            )
        }

        let action: String
        if let actionArg = syntax.argument(named: "action") {
            guard let name = actionArg.expression.identifierName ?? String(syntax: actionArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnGeometryChangeModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "geometryChange"
        }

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
    private static var throttleInterval: Duration { .milliseconds(33) }

    private struct QuantizedPayload: Equatable, Sendable {
        let a: Double
        let b: Double
        let c: Double
        let d: Double
    }

    let property: GeometryProperty
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var lastDispatchTime: ContinuousClock.Instant?
    @State private var lastDispatchedPayload: QuantizedPayload?
    @State private var pendingTrailingTask: Task<Void, Never>?

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        SwiftUI.Group {
            switch property {
            case .size:
                content.onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newValue in
                    let payload = QuantizedPayload(
                        a: Self.quantize(newValue.width),
                        b: Self.quantize(newValue.height),
                        c: 0,
                        d: 0
                    )
                    emitThrottled(payload: payload, activeNode: activeNode, activeSession: activeSession, frozen: frozen)
                }
            case .frame:
                content.onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { newValue in
                    let payload = QuantizedPayload(
                        a: Self.quantize(newValue.origin.x),
                        b: Self.quantize(newValue.origin.y),
                        c: Self.quantize(newValue.width),
                        d: Self.quantize(newValue.height)
                    )
                    emitThrottled(payload: payload, activeNode: activeNode, activeSession: activeSession, frozen: frozen)
                }
            case .origin:
                content.onGeometryChange(for: CGPoint.self) { proxy in
                    proxy.frame(in: .global).origin
                } action: { newValue in
                    let payload = QuantizedPayload(
                        a: Self.quantize(newValue.x),
                        b: Self.quantize(newValue.y),
                        c: 0,
                        d: 0
                    )
                    emitThrottled(payload: payload, activeNode: activeNode, activeSession: activeSession, frozen: frozen)
                }
            case .safeAreaInsets:
                content.onGeometryChange(for: EdgeInsets.self) { proxy in
                    proxy.safeAreaInsets
                } action: { newValue in
                    let payload = QuantizedPayload(
                        a: Self.quantize(newValue.top),
                        b: Self.quantize(newValue.leading),
                        c: Self.quantize(newValue.bottom),
                        d: Self.quantize(newValue.trailing)
                    )
                    emitThrottled(payload: payload, activeNode: activeNode, activeSession: activeSession, frozen: frozen)
                }
            }
        }
        .onDisappear {
            pendingTrailingTask?.cancel()
            pendingTrailingTask = nil
        }
    }

    private static func quantize(_ value: CGFloat) -> Double {
        let doubleValue = Double(value)
        guard doubleValue.isFinite else { return 0 }
        // Quantize to 0.5pt to coalesce sub-pixel layout jitter while remaining accurate.
        return (doubleValue * 2.0).rounded() / 2.0
    }

    private func emitThrottled(
        payload: QuantizedPayload,
        activeNode: FyreNode?,
        activeSession: FyreTabSession?,
        frozen: Bool
    ) {
        guard !frozen, let activeNode, let activeSession else { return }
        if payload == lastDispatchedPayload, pendingTrailingTask == nil {
            return
        }

        let now = ContinuousClock.now
        if let lastTime = lastDispatchTime {
            let elapsed = lastTime.duration(to: now)
            if elapsed < Self.throttleInterval {
                let remaining = max(Duration.milliseconds(1), Self.throttleInterval - elapsed)
                pendingTrailingTask?.cancel()
                pendingTrailingTask = Task { @MainActor in
                    do {
                        try await Task.sleep(for: remaining)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    pendingTrailingTask = nil
                    guard payload != lastDispatchedPayload else { return }
                    lastDispatchTime = ContinuousClock.now
                    lastDispatchedPayload = payload
                    dispatch(payload: payload, nodeID: activeNode.id, session: activeSession)
                }
                return
            }
        }

        pendingTrailingTask?.cancel()
        pendingTrailingTask = nil
        lastDispatchTime = now
        lastDispatchedPayload = payload
        dispatch(payload: payload, nodeID: activeNode.id, session: activeSession)
    }

    private func dispatch(payload: QuantizedPayload, nodeID: FyreNodeID, session: FyreTabSession) {
        let detail: [String: Any] = switch property {
        case .size:
            ["width": payload.a, "height": payload.b]
        case .frame:
            ["x": payload.a, "y": payload.b, "width": payload.c, "height": payload.d]
        case .origin:
            ["x": payload.a, "y": payload.b]
        case .safeAreaInsets:
            ["top": payload.a, "leading": payload.b, "bottom": payload.c, "trailing": payload.d]
        }
        session.dispatchCustomEvent(nodeID, name: eventName, detail: detail)
    }
}
