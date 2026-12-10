import SwiftUI
import FyreBridge

/// Modifier for observing scroll geometry changes in `ScrollView`s.
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
public enum OnScrollGeometryChangeModifier: @unchecked Sendable {
    case onScrollGeometryChange(action: String)
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension OnScrollGeometryChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onScrollGeometryChange" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["action"],
            maxUnlabeled: 0,
            modifier: "OnScrollGeometryChangeModifier"
        )
        let action: String
        if let actionArg = syntax.argument(named: "action") {
            guard let name = actionArg.expression.identifierName ?? String(syntax: actionArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnScrollGeometryChangeModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "scrollGeometryChange"
        }
        self = .onScrollGeometryChange(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onScrollGeometryChange(let action):
            OnScrollGeometryChangeModifierBody(eventName: action, content: _content)
        }
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct OnScrollGeometryChangeModifierBody<Content: View>: View {
    private static var throttleInterval: Duration { .milliseconds(33) }

    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var lastDispatchTime: ContinuousClock.Instant?
    @State private var lastDispatchedValue: ScrollGeometryData?
    @State private var pendingTrailingTask: Task<Void, Never>?

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content
            .onScrollGeometryChange(for: ScrollGeometryData.self) { geometry in
                ScrollGeometryData(
                    contentOffsetX: ScrollGeometryData.quantize(geometry.contentOffset.x),
                    contentOffsetY: ScrollGeometryData.quantize(geometry.contentOffset.y),
                    contentSizeWidth: ScrollGeometryData.quantize(geometry.contentSize.width),
                    contentSizeHeight: ScrollGeometryData.quantize(geometry.contentSize.height),
                    containerSizeWidth: ScrollGeometryData.quantize(geometry.containerSize.width),
                    containerSizeHeight: ScrollGeometryData.quantize(geometry.containerSize.height),
                    visibleRectX: ScrollGeometryData.quantize(geometry.visibleRect.origin.x),
                    visibleRectY: ScrollGeometryData.quantize(geometry.visibleRect.origin.y),
                    visibleRectWidth: ScrollGeometryData.quantize(geometry.visibleRect.size.width),
                    visibleRectHeight: ScrollGeometryData.quantize(geometry.visibleRect.size.height),
                    contentInsetsTop: ScrollGeometryData.quantize(geometry.contentInsets.top),
                    contentInsetsLeading: ScrollGeometryData.quantize(geometry.contentInsets.leading),
                    contentInsetsBottom: ScrollGeometryData.quantize(geometry.contentInsets.bottom),
                    contentInsetsTrailing: ScrollGeometryData.quantize(geometry.contentInsets.trailing)
                )
            } action: { oldValue, newValue in
                guard !frozen, let activeNode, let activeSession else { return }
                emitThrottled(
                    oldValue: oldValue,
                    newValue: newValue,
                    nodeID: activeNode.id,
                    session: activeSession
                )
            }
            .onDisappear {
                pendingTrailingTask?.cancel()
                pendingTrailingTask = nil
            }
    }

    private func emitThrottled(
        oldValue: ScrollGeometryData,
        newValue: ScrollGeometryData,
        nodeID: FyreNodeID,
        session: FyreTabSession
    ) {
        if newValue == lastDispatchedValue, pendingTrailingTask == nil {
            return
        }

        let now = ContinuousClock.now
        if let lastTime = lastDispatchTime {
            let elapsed = lastTime.duration(to: now)
            if elapsed < Self.throttleInterval {
                let remaining = max(Duration.milliseconds(1), Self.throttleInterval - elapsed)
                let baselineOldValue = lastDispatchedValue ?? oldValue
                pendingTrailingTask?.cancel()
                pendingTrailingTask = Task { @MainActor in
                    do {
                        try await Task.sleep(for: remaining)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    pendingTrailingTask = nil
                    guard newValue != lastDispatchedValue else { return }
                    lastDispatchTime = ContinuousClock.now
                    lastDispatchedValue = newValue
                    dispatch(oldValue: baselineOldValue, newValue: newValue, nodeID: nodeID, session: session)
                }
                return
            }
        }

        pendingTrailingTask?.cancel()
        pendingTrailingTask = nil
        lastDispatchTime = now
        lastDispatchedValue = newValue
        dispatch(oldValue: oldValue, newValue: newValue, nodeID: nodeID, session: session)
    }

    private func dispatch(
        oldValue: ScrollGeometryData,
        newValue: ScrollGeometryData,
        nodeID: FyreNodeID,
        session: FyreTabSession
    ) {
        var detail = newValue.dictionary
        detail["oldValue"] = oldValue.dictionary
        session.dispatchCustomEvent(nodeID, name: eventName, detail: detail)
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct ScrollGeometryData: Equatable, Sendable {
    let contentOffsetX: Double
    let contentOffsetY: Double
    let contentSizeWidth: Double
    let contentSizeHeight: Double
    let containerSizeWidth: Double
    let containerSizeHeight: Double
    let visibleRectX: Double
    let visibleRectY: Double
    let visibleRectWidth: Double
    let visibleRectHeight: Double
    let contentInsetsTop: Double
    let contentInsetsLeading: Double
    let contentInsetsBottom: Double
    let contentInsetsTrailing: Double

    static func quantize(_ value: CGFloat) -> Double {
        let d = Double(value)
        guard d.isFinite else { return 0 }
        return (d * 2.0).rounded() / 2.0
    }

    var dictionary: [String: Any] {
        [
            "contentOffset": ["x": contentOffsetX, "y": contentOffsetY],
            "contentSize": ["width": contentSizeWidth, "height": contentSizeHeight],
            "containerSize": ["width": containerSizeWidth, "height": containerSizeHeight],
            "visibleRect": [
                "x": visibleRectX,
                "y": visibleRectY,
                "width": visibleRectWidth,
                "height": visibleRectHeight
            ],
            "contentInsets": [
                "top": contentInsetsTop,
                "leading": contentInsetsLeading,
                "bottom": contentInsetsBottom,
                "trailing": contentInsetsTrailing
            ]
        ]
    }
}
