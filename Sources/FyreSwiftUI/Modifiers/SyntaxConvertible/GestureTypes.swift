import SwiftUI

// MARK: - GestureMask

extension GestureMask: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = GestureMask()
            for element in elements {
                guard let mask = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(mask)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> GestureMask? {
        guard let name = syntax.memberName(allowingBase: "GestureMask") else {
            return nil
        }

        switch name {
        case "all":
            return .all
        case "gesture":
            return .gesture
        case "subviews":
            return .subviews
        case "none":
            return GestureMask.none
        default:
            return nil
        }
    }
}

// MARK: - ParsedCoordinateSpace

/// A parsed coordinate space that can be used with DragGesture.
/// Supports .local, .global, and .named("name") coordinate spaces.
public enum ParsedCoordinateSpace: Sendable, Equatable {
    case local
    case global
    case named(String)

    /// Convert to SwiftUI's CoordinateSpace for use with gestures.
    var coordinateSpace: CoordinateSpace {
        switch self {
        case .local:
            return .local
        case .global:
            return .global
        case .named(let name):
            return .named(name)
        }
    }
}

extension ParsedCoordinateSpace: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access like .local, .global, CoordinateSpace.local
        if let name = syntax.memberName(allowingBase: "CoordinateSpace") {
            switch name {
            case "local":
                self = .local
            case "global":
                self = .global
            default:
                return nil
            }
            return
        }

        // Handle function call like .named("mySpace") or CoordinateSpace.named("mySpace")
        if case .call(let call) = syntax,
           call.callee.memberName(allowingBase: "CoordinateSpace") == "named",
           call.arguments.count == 1,
           let name = call.unlabeledArgument(at: 0).flatMap({ String(syntax: $0.expression) }) {
            self = .named(name)
            return
        }

        return nil
    }
}

// MARK: - ParsedGesture

/// A fully parsed gesture including base type, composition, and callback event names.
/// Can be converted to `AnyGesture<Void>` for application to views.
public struct ParsedGesture: Sendable {
    /// The base gesture type with its parameters.
    public let base: BaseGesture

    /// Event name to dispatch on gesture change (for continuous gestures).
    public let onChanged: String?

    /// Event name to dispatch on gesture end.
    public let onEnded: String?

    /// Base gesture types.
    public indirect enum BaseGesture: Sendable {
        case drag(minimumDistance: CGFloat, coordinateSpace: ParsedCoordinateSpace)
        case magnification(minimumScaleDelta: CGFloat)
        case rotation(minimumAngleDelta: Angle)
        case longPress(minimumDuration: Double, maximumDistance: CGFloat)
        case tap(count: Int)

        // Composed gestures
        case sequenced(first: BaseGesture, second: BaseGesture)
        case simultaneous(first: BaseGesture, second: BaseGesture)
        case exclusive(first: BaseGesture, second: BaseGesture)
    }

    public init(base: BaseGesture, onChanged: String? = nil, onEnded: String? = nil) {
        self.base = base
        self.onChanged = onChanged
        self.onEnded = onEnded
    }
}

extension ParsedGesture: SyntaxConvertible {
    private static func parseCallbackEventName(_ expr: ModifierExpr) -> String? {
        if case .identifier(let name) = expr {
            guard !name.isEmpty, !name.hasPrefix("$") else { return nil }
            return name
        }
        guard let stringValue = String(syntax: expr), !stringValue.isEmpty else {
            return nil
        }
        return stringValue
    }

    public init?(syntax: ModifierExpr) {
        guard case .call(let functionCall) = syntax else {
            return nil
        }

        // Walk up the chain iteratively to collect onChanged/onEnded calls
        var onChanged: String? = nil
        var onEnded: String? = nil
        var currentCall: ModifierCall = functionCall

        while case .member(let base?, let methodName) = currentCall.callee,
              case .call(let baseCall) = base {
            if methodName == "onChanged" {
                guard currentCall.arguments.count == 1,
                      let arg = currentCall.unlabeledArgument(at: 0),
                      let eventName = Self.parseCallbackEventName(arg.expression) else {
                    return nil
                }
                onChanged = eventName
                currentCall = baseCall
            } else if methodName == "onEnded" {
                guard currentCall.arguments.count == 1,
                      let arg = currentCall.unlabeledArgument(at: 0),
                      let eventName = Self.parseCallbackEventName(arg.expression) else {
                    return nil
                }
                onEnded = eventName
                currentCall = baseCall
            } else {
                break
            }
        }

        guard let baseGesture = BaseGesture(syntax: .call(currentCall)) else {
            return nil
        }

        self.base = baseGesture
        self.onChanged = onChanged
        self.onEnded = onEnded
    }
}

extension ParsedGesture.BaseGesture: SyntaxConvertible {
    private enum CompositionKind {
        case sequenced
        case simultaneous
        case exclusive
    }

    private enum ParseStep {
        case parse(ModifierExpr)
        case compose(CompositionKind)
    }

    public init?(syntax: ModifierExpr) {
        // Iteratively parse composed gesture trees using an explicit work stack (zero recursion).
        let maxNodes = 64
        var processedNodes = 0
        var workStack: [ParseStep] = [.parse(syntax)]
        var valueStack: [ParsedGesture.BaseGesture] = []

        while let step = workStack.popLast() {
            switch step {
            case .compose(let kind):
                guard valueStack.count >= 2 else { return nil }
                let second = valueStack.removeLast()
                let first = valueStack.removeLast()
                switch kind {
                case .sequenced:
                    valueStack.append(.sequenced(first: first, second: second))
                case .simultaneous:
                    valueStack.append(.simultaneous(first: first, second: second))
                case .exclusive:
                    valueStack.append(.exclusive(first: first, second: second))
                }

            case .parse(let expr):
                processedNodes += 1
                guard processedNodes <= maxNodes,
                      case .call(let call) = expr else {
                    return nil
                }

                // Check if this is a composed gesture (method call on another gesture)
                if case .member(let baseExpr?, let methodName) = call.callee {
                    let kind: CompositionKind
                    let secondExpr: ModifierExpr

                    switch methodName {
                    case "sequenced":
                        guard call.arguments.count == 1,
                              let beforeArg = call.argument(named: "before") else { return nil }
                        kind = .sequenced
                        secondExpr = beforeArg.expression
                    case "simultaneously":
                        guard call.arguments.count == 1,
                              let withArg = call.argument(named: "with") else { return nil }
                        kind = .simultaneous
                        secondExpr = withArg.expression
                    case "exclusively":
                        guard call.arguments.count == 1,
                              let beforeArg = call.argument(named: "before") else { return nil }
                        kind = .exclusive
                        secondExpr = beforeArg.expression
                    default:
                        return nil
                    }

                    // Push in reverse order so LIFO evaluates `first`, then `second`, then `.compose(kind)`.
                    workStack.append(.compose(kind))
                    workStack.append(.parse(secondExpr))
                    workStack.append(.parse(baseExpr))
                    continue
                }

                guard let simple = Self.parseSimpleGesture(call) else {
                    return nil
                }
                valueStack.append(simple)
            }
        }

        guard valueStack.count == 1, let result = valueStack.first else {
            return nil
        }
        self = result
    }

    private static func parseSimpleGesture(_ call: ModifierCall) -> ParsedGesture.BaseGesture? {
        if call.isInitializerCall(for: "DragGesture", allowImplicitInit: false) {
            var minimumDistance: CGFloat?
            var coordinateSpace: ParsedCoordinateSpace?
            for arg in call.arguments {
                switch arg.label {
                case "minimumDistance":
                    guard minimumDistance == nil,
                          let parsed = CGFloat(nonNegativeFiniteSyntax: arg.expression) else {
                        return nil
                    }
                    minimumDistance = parsed
                case "coordinateSpace":
                    guard coordinateSpace == nil,
                          let parsed = ParsedCoordinateSpace(syntax: arg.expression) else {
                        return nil
                    }
                    coordinateSpace = parsed
                default:
                    return nil
                }
            }
            return .drag(
                minimumDistance: minimumDistance ?? 10,
                coordinateSpace: coordinateSpace ?? .local
            )
        }

        if call.isInitializerCall(for: ["MagnificationGesture", "MagnifyGesture"], allowImplicitInit: false) {
            var minimumScaleDelta: CGFloat?
            for arg in call.arguments {
                switch arg.label {
                case "minimumScaleDelta":
                    guard minimumScaleDelta == nil,
                          let parsed = CGFloat(nonNegativeFiniteSyntax: arg.expression) else {
                        return nil
                    }
                    minimumScaleDelta = parsed
                default:
                    return nil
                }
            }
            return .magnification(minimumScaleDelta: minimumScaleDelta ?? 0.01)
        }

        if call.isInitializerCall(for: ["RotationGesture", "RotateGesture"], allowImplicitInit: false) {
            var minimumAngleDelta: Angle?
            for arg in call.arguments {
                switch arg.label {
                case "minimumAngleDelta":
                    guard minimumAngleDelta == nil,
                          let parsed = Angle(syntax: arg.expression),
                          parsed.degrees.isFinite else {
                        return nil
                    }
                    minimumAngleDelta = parsed
                default:
                    return nil
                }
            }
            return .rotation(minimumAngleDelta: minimumAngleDelta ?? .degrees(1))
        }

        if call.isInitializerCall(for: "LongPressGesture", allowImplicitInit: false) {
            var minimumDuration: Double?
            var maximumDistance: CGFloat?
            for arg in call.arguments {
                switch arg.label {
                case "minimumDuration":
                    guard minimumDuration == nil,
                          let parsed = Double(nonNegativeFiniteSyntax: arg.expression) else {
                        return nil
                    }
                    minimumDuration = parsed
                case "maximumDistance":
                    guard maximumDistance == nil,
                          let parsed = CGFloat(nonNegativeFiniteSyntax: arg.expression) else {
                        return nil
                    }
                    maximumDistance = parsed
                default:
                    return nil
                }
            }
            return .longPress(
                minimumDuration: minimumDuration ?? 0.5,
                maximumDistance: maximumDistance ?? 10
            )
        }

        if call.isInitializerCall(for: "TapGesture", allowImplicitInit: false) {
            var count: Int?
            for arg in call.arguments {
                switch arg.label {
                case "count":
                    guard count == nil,
                          let parsed = Int(syntax: arg.expression),
                          parsed > 0 else {
                        return nil
                    }
                    count = parsed
                default:
                    return nil
                }
            }
            return .tap(count: count ?? 1)
        }

        return nil
    }
}

// MARK: - AnyGesture Creation

extension ParsedGesture {
    /// Equatable value payload used for arbitrary dynamic gesture compositions via `AnyGesture`.
    /// All numeric values are pre-sanitized to finite `Double` so equality is always reflexive
    /// and JSON serialization never drops events with `FYRE-EVT-001`.
    private indirect enum GesturePayload: Equatable, Sendable {
        case drag(
            locationX: Double,
            locationY: Double,
            startX: Double,
            startY: Double,
            translationWidth: Double,
            translationHeight: Double,
            velocityWidth: Double,
            velocityHeight: Double
        )
        case magnification(Double)
        case rotation(Double)
        case longPress(isPressing: Bool, minimumDuration: Double)
        case tap(count: Int)
        case sequencedFirst(GesturePayload)
        case sequencedSecond(first: GesturePayload, second: GesturePayload?)
        case simultaneous(first: GesturePayload?, second: GesturePayload?)
        case exclusiveFirst(GesturePayload)
        case exclusiveSecond(GesturePayload)
        case unsupported

        func toDetailDictionary() -> [String: Any] {
            switch self {
            case let .drag(locX, locY, startX, startY, transW, transH, velW, velH):
                return [
                    "type": "drag",
                    "location": ["x": locX, "y": locY],
                    "startLocation": ["x": startX, "y": startY],
                    "translation": ["width": transW, "height": transH],
                    "velocity": ["width": velW, "height": velH],
                ]
            case .magnification(let scale):
                return ["type": "magnification", "magnification": scale]
            case .rotation(let degrees):
                return ["type": "rotation", "rotation": degrees]
            case .longPress(let isPressing, let minimumDuration):
                return ["type": "longPress", "isPressing": isPressing, "minimumDuration": minimumDuration]
            case .tap(let count):
                return ["type": "tap", "count": count]
            case .sequencedFirst(let first):
                return ["phase": "first", "first": first.toDetailDictionary()]
            case .sequencedSecond(let first, let second):
                var dict: [String: Any] = [
                    "phase": "second",
                    "first": first.toDetailDictionary(),
                ]
                if let second {
                    dict["second"] = second.toDetailDictionary()
                }
                return dict
            case .simultaneous(let first, let second):
                var dict: [String: Any] = [:]
                if let first {
                    dict["first"] = first.toDetailDictionary()
                }
                if let second {
                    dict["second"] = second.toDetailDictionary()
                }
                return dict
            case .exclusiveFirst(let first):
                return ["branch": "first", "gesture": first.toDetailDictionary()]
            case .exclusiveSecond(let second):
                return ["branch": "second", "gesture": second.toDetailDictionary()]
            case .unsupported:
                return ["type": "unsupported"]
            }
        }
    }

    private static func finiteDouble(_ value: CGFloat) -> Double {
        let doubleValue = Double(value)
        guard doubleValue.isFinite else { return 0 }
        return doubleValue == 0 ? 0 : doubleValue
    }

    private static func finiteDouble(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return value == 0 ? 0 : value
    }

    #if !os(tvOS)
    private static func dragDetail(from value: DragGesture.Value) -> [String: Any] {
        [
            "location": ["x": finiteDouble(value.location.x), "y": finiteDouble(value.location.y)],
            "startLocation": ["x": finiteDouble(value.startLocation.x), "y": finiteDouble(value.startLocation.y)],
            "translation": ["width": finiteDouble(value.translation.width), "height": finiteDouble(value.translation.height)],
            "velocity": ["width": finiteDouble(value.velocity.width), "height": finiteDouble(value.velocity.height)],
        ]
    }
    #endif

    /// Creates an `AnyGesture<Void>` from this parsed gesture.
    /// The gesture has callbacks attached that dispatch custom events via `FyreTabSession`.
    @MainActor
    public func makeGesture(node: FyreNode, session: FyreTabSession) -> AnyGesture<Void> {
        makeGestureFromBase(base, node: node, session: session)
    }

    @MainActor
    private func makeGestureFromBase(_ base: BaseGesture, node: FyreNode, session: FyreTabSession) -> AnyGesture<Void> {
        switch base {
        #if !os(tvOS)
        case .drag(let minimumDistance, let coordinateSpace):
            return AnyGesture(
                DragGesture(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace.coordinateSpace)
                    .onChanged { value in
                        dispatchEvent(onChanged ?? "drag", node: node, session: session, detail: Self.dragDetail(from: value))
                    }
                    .onEnded { value in
                        dispatchEvent(onEnded ?? "dragEnd", node: node, session: session, detail: Self.dragDetail(from: value))
                    }
                    .map { _ in () }
            )
        #else
        case .drag:
            return makeUnsupportedGesture()
        #endif

        #if !os(tvOS) && !os(watchOS)
        case .magnification(let minimumScaleDelta):
            return AnyGesture(
                MagnificationGesture(minimumScaleDelta: minimumScaleDelta)
                    .onChanged { value in
                        dispatchEvent(
                            onChanged ?? "magnify",
                            node: node,
                            session: session,
                            detail: ["magnification": Self.finiteDouble(value)]
                        )
                    }
                    .onEnded { value in
                        dispatchEvent(
                            onEnded ?? "magnifyEnd",
                            node: node,
                            session: session,
                            detail: ["magnification": Self.finiteDouble(value)]
                        )
                    }
                    .map { _ in () }
            )

        case .rotation(let minimumAngleDelta):
            return AnyGesture(
                RotationGesture(minimumAngleDelta: minimumAngleDelta)
                    .onChanged { value in
                        dispatchEvent(
                            onChanged ?? "rotate",
                            node: node,
                            session: session,
                            detail: ["rotation": Self.finiteDouble(value.degrees)]
                        )
                    }
                    .onEnded { value in
                        dispatchEvent(
                            onEnded ?? "rotateEnd",
                            node: node,
                            session: session,
                            detail: ["rotation": Self.finiteDouble(value.degrees)]
                        )
                    }
                    .map { _ in () }
            )
        #else
        case .magnification, .rotation:
            return makeUnsupportedGesture()
        #endif

        case .longPress(let minimumDuration, let maximumDistance):
            let duration = Self.finiteDouble(minimumDuration)
            let gesture = makeLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance)
            if let onChanged {
                return AnyGesture(
                    gesture
                        .onChanged { isPressing in
                            dispatchEvent(onChanged, node: node, session: session, detail: [
                                "isPressing": isPressing,
                                "minimumDuration": duration,
                            ])
                        }
                        .onEnded { _ in
                            dispatchEvent(onEnded ?? "longPress", node: node, session: session, detail: [
                                "minimumDuration": duration,
                            ])
                        }
                        .map { _ in () }
                )
            }
            return AnyGesture(
                gesture
                    .onEnded { _ in
                        dispatchEvent(onEnded ?? "longPress", node: node, session: session, detail: [
                            "minimumDuration": duration,
                        ])
                    }
                    .map { _ in () }
            )

        case .tap(let count):
            return AnyGesture(
                TapGesture(count: count)
                    .onEnded {
                        dispatchEvent(onEnded ?? "tap", node: node, session: session, detail: ["count": count])
                    }
                    .map { _ in () }
            )

        case .sequenced(let first, let second):
            return makeSequencedGesture(first: first, second: second, node: node, session: session)

        case .simultaneous(let first, let second):
            return makeSimultaneousGesture(first: first, second: second, node: node, session: session)

        case .exclusive(let first, let second):
            return makeExclusiveGesture(first: first, second: second, node: node, session: session)
        }
    }

    // MARK: - Dynamic Composed Value Gesture Builder

    @MainActor
    private func buildValueGesture(_ base: BaseGesture) -> AnyGesture<GesturePayload> {
        switch base {
        #if !os(tvOS)
        case .drag(let minimumDistance, let coordinateSpace):
            return AnyGesture(
                DragGesture(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace.coordinateSpace)
                    .map { value in
                        GesturePayload.drag(
                            locationX: Self.finiteDouble(value.location.x),
                            locationY: Self.finiteDouble(value.location.y),
                            startX: Self.finiteDouble(value.startLocation.x),
                            startY: Self.finiteDouble(value.startLocation.y),
                            translationWidth: Self.finiteDouble(value.translation.width),
                            translationHeight: Self.finiteDouble(value.translation.height),
                            velocityWidth: Self.finiteDouble(value.velocity.width),
                            velocityHeight: Self.finiteDouble(value.velocity.height)
                        )
                    }
            )
        #else
        case .drag:
            return AnyGesture(
                LongPressGesture(minimumDuration: .greatestFiniteMagnitude)
                    .map { _ in GesturePayload.unsupported }
            )
        #endif

        #if !os(tvOS) && !os(watchOS)
        case .magnification(let minimumScaleDelta):
            return AnyGesture(
                MagnificationGesture(minimumScaleDelta: minimumScaleDelta)
                    .map { GesturePayload.magnification(Self.finiteDouble($0)) }
            )

        case .rotation(let minimumAngleDelta):
            return AnyGesture(
                RotationGesture(minimumAngleDelta: minimumAngleDelta)
                    .map { GesturePayload.rotation(Self.finiteDouble($0.degrees)) }
            )
        #else
        case .magnification, .rotation:
            return AnyGesture(
                LongPressGesture(minimumDuration: .greatestFiniteMagnitude)
                    .map { _ in GesturePayload.unsupported }
            )
        #endif

        case .longPress(let minimumDuration, let maximumDistance):
            let duration = Self.finiteDouble(minimumDuration)
            return AnyGesture(
                makeLongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance)
                    .map { GesturePayload.longPress(isPressing: $0, minimumDuration: duration) }
            )

        case .tap(let count):
            return AnyGesture(
                TapGesture(count: count)
                    .map { GesturePayload.tap(count: count) }
            )

        case .sequenced(let first, let second):
            let firstGesture = buildValueGesture(first)
            let secondGesture = buildValueGesture(second)
            return AnyGesture(
                firstGesture
                    .sequenced(before: secondGesture)
                    .map { value in
                        switch value {
                        case .first(let firstPayload):
                            return GesturePayload.sequencedFirst(firstPayload)
                        case .second(let firstPayload, let secondPayload):
                            return GesturePayload.sequencedSecond(first: firstPayload, second: secondPayload)
                        }
                    }
            )

        case .simultaneous(let first, let second):
            let firstGesture = buildValueGesture(first)
            let secondGesture = buildValueGesture(second)
            return AnyGesture(
                firstGesture
                    .simultaneously(with: secondGesture)
                    .map { value in
                        GesturePayload.simultaneous(first: value.first, second: value.second)
                    }
            )

        case .exclusive(let first, let second):
            let firstGesture = buildValueGesture(first)
            let secondGesture = buildValueGesture(second)
            return AnyGesture(
                firstGesture
                    .exclusively(before: secondGesture)
                    .map { value in
                        switch value {
                        case .first(let firstPayload):
                            return GesturePayload.exclusiveFirst(firstPayload)
                        case .second(let secondPayload):
                            return GesturePayload.exclusiveSecond(secondPayload)
                        }
                    }
            )
        }
    }

    // MARK: - Composed Gestures

    @MainActor
    private func makeSequencedGesture(first: BaseGesture, second: BaseGesture, node: FyreNode, session: FyreTabSession) -> AnyGesture<Void> {
        #if !os(tvOS)
        if case .longPress(let duration, let maxDistance) = first,
           case .drag(let minDistance, let coordinateSpace) = second {
            return AnyGesture(
                LongPressGesture(minimumDuration: duration, maximumDistance: maxDistance)
                    .sequenced(before: DragGesture(minimumDistance: minDistance, coordinateSpace: coordinateSpace.coordinateSpace))
                    .onChanged { value in
                        switch value {
                        case .first(true):
                            dispatchEvent(onChanged ?? "sequencedGesture", node: node, session: session, detail: [
                                "phase": "longPress",
                                "completed": true,
                            ])
                        case .second(true, let drag):
                            if let drag {
                                dispatchEvent(onChanged ?? "sequencedGesture", node: node, session: session, detail: [
                                    "phase": "drag",
                                    "location": ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)],
                                    "translation": ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)],
                                    "velocity": ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)],
                                ])
                            }
                        default:
                            break
                        }
                    }
                    .onEnded { value in
                        if case .second(true, let drag) = value, let drag {
                            dispatchEvent(onEnded ?? "sequencedGestureEnd", node: node, session: session, detail: [
                                "first": ["type": "longPress", "completed": true],
                                "second": [
                                    "type": "drag",
                                    "location": ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)],
                                    "translation": ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)],
                                    "velocity": ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)],
                                ],
                            ])
                        }
                    }
                    .map { _ in () }
            )
        }

        if case .tap(let count) = first,
           case .drag(let minDistance, let coordinateSpace) = second {
            return AnyGesture(
                TapGesture(count: count)
                    .map { true }
                    .sequenced(before: DragGesture(minimumDistance: minDistance, coordinateSpace: coordinateSpace.coordinateSpace))
                    .onChanged { value in
                        switch value {
                        case .first:
                            dispatchEvent(onChanged ?? "sequencedGesture", node: node, session: session, detail: [
                                "phase": "tap",
                                "count": count,
                            ])
                        case .second(_, let drag):
                            if let drag {
                                dispatchEvent(onChanged ?? "sequencedGesture", node: node, session: session, detail: [
                                    "phase": "drag",
                                    "location": ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)],
                                    "translation": ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)],
                                    "velocity": ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)],
                                ])
                            }
                        }
                    }
                    .onEnded { value in
                        if case .second(_, let drag) = value, let drag {
                            dispatchEvent(onEnded ?? "sequencedGestureEnd", node: node, session: session, detail: [
                                "first": ["type": "tap", "count": count],
                                "second": [
                                    "type": "drag",
                                    "location": ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)],
                                    "translation": ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)],
                                    "velocity": ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)],
                                ],
                            ])
                        }
                    }
                    .map { _ in () }
            )
        }
        #endif

        // General dynamic composition so any sequenced gesture pair or nested chain preserves `second`.
        let composed = buildValueGesture(.sequenced(first: first, second: second))
        return AnyGesture(
            composed
                .onChanged { payload in
                    dispatchEvent(onChanged ?? "sequencedGesture", node: node, session: session, detail: payload.toDetailDictionary())
                }
                .onEnded { payload in
                    dispatchEvent(onEnded ?? "sequencedGestureEnd", node: node, session: session, detail: payload.toDetailDictionary())
                }
                .map { _ in () }
        )
    }

    @MainActor
    private func makeSimultaneousGesture(first: BaseGesture, second: BaseGesture, node: FyreNode, session: FyreTabSession) -> AnyGesture<Void> {
        #if !os(tvOS) && !os(watchOS)
        if case .magnification(let scaleDelta) = first,
           case .rotation(let angleDelta) = second {
            return AnyGesture(
                MagnificationGesture(minimumScaleDelta: scaleDelta)
                    .simultaneously(with: RotationGesture(minimumAngleDelta: angleDelta))
                    .onChanged { value in
                        var detail: [String: Any] = [:]
                        if let mag = value.first { detail["magnification"] = Self.finiteDouble(mag) }
                        if let rot = value.second { detail["rotation"] = Self.finiteDouble(rot.degrees) }
                        dispatchEvent(onChanged ?? "simultaneousGesture", node: node, session: session, detail: detail)
                    }
                    .onEnded { value in
                        var detail: [String: Any] = [:]
                        if let mag = value.first { detail["magnification"] = Self.finiteDouble(mag) }
                        if let rot = value.second { detail["rotation"] = Self.finiteDouble(rot.degrees) }
                        dispatchEvent(onEnded ?? "simultaneousGestureEnd", node: node, session: session, detail: detail)
                    }
                    .map { _ in () }
            )
        }

        if case .rotation(let angleDelta) = first,
           case .magnification(let scaleDelta) = second {
            return AnyGesture(
                RotationGesture(minimumAngleDelta: angleDelta)
                    .simultaneously(with: MagnificationGesture(minimumScaleDelta: scaleDelta))
                    .onChanged { value in
                        var detail: [String: Any] = [:]
                        if let rot = value.first { detail["rotation"] = Self.finiteDouble(rot.degrees) }
                        if let mag = value.second { detail["magnification"] = Self.finiteDouble(mag) }
                        dispatchEvent(onChanged ?? "simultaneousGesture", node: node, session: session, detail: detail)
                    }
                    .onEnded { value in
                        var detail: [String: Any] = [:]
                        if let rot = value.first { detail["rotation"] = Self.finiteDouble(rot.degrees) }
                        if let mag = value.second { detail["magnification"] = Self.finiteDouble(mag) }
                        dispatchEvent(onEnded ?? "simultaneousGestureEnd", node: node, session: session, detail: detail)
                    }
                    .map { _ in () }
            )
        }

        if case .drag(let minDistance, let coordinateSpace) = first,
           case .rotation(let angleDelta) = second {
            return AnyGesture(
                DragGesture(minimumDistance: minDistance, coordinateSpace: coordinateSpace.coordinateSpace)
                    .simultaneously(with: RotationGesture(minimumAngleDelta: angleDelta))
                    .onChanged { value in
                        var detail: [String: Any] = [:]
                        if let drag = value.first {
                            detail["location"] = ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)]
                            detail["translation"] = ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)]
                            detail["velocity"] = ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)]
                        }
                        if let rot = value.second { detail["rotation"] = Self.finiteDouble(rot.degrees) }
                        dispatchEvent(onChanged ?? "simultaneousGesture", node: node, session: session, detail: detail)
                    }
                    .onEnded { value in
                        var detail: [String: Any] = [:]
                        if let drag = value.first {
                            detail["location"] = ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)]
                            detail["translation"] = ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)]
                            detail["velocity"] = ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)]
                        }
                        if let rot = value.second { detail["rotation"] = Self.finiteDouble(rot.degrees) }
                        dispatchEvent(onEnded ?? "simultaneousGestureEnd", node: node, session: session, detail: detail)
                    }
                    .map { _ in () }
            )
        }

        if case .drag(let minDistance, let coordinateSpace) = first,
           case .magnification(let scaleDelta) = second {
            return AnyGesture(
                DragGesture(minimumDistance: minDistance, coordinateSpace: coordinateSpace.coordinateSpace)
                    .simultaneously(with: MagnificationGesture(minimumScaleDelta: scaleDelta))
                    .onChanged { value in
                        var detail: [String: Any] = [:]
                        if let drag = value.first {
                            detail["location"] = ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)]
                            detail["translation"] = ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)]
                            detail["velocity"] = ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)]
                        }
                        if let mag = value.second { detail["magnification"] = Self.finiteDouble(mag) }
                        dispatchEvent(onChanged ?? "simultaneousGesture", node: node, session: session, detail: detail)
                    }
                    .onEnded { value in
                        var detail: [String: Any] = [:]
                        if let drag = value.first {
                            detail["location"] = ["x": Self.finiteDouble(drag.location.x), "y": Self.finiteDouble(drag.location.y)]
                            detail["translation"] = ["width": Self.finiteDouble(drag.translation.width), "height": Self.finiteDouble(drag.translation.height)]
                            detail["velocity"] = ["width": Self.finiteDouble(drag.velocity.width), "height": Self.finiteDouble(drag.velocity.height)]
                        }
                        if let mag = value.second { detail["magnification"] = Self.finiteDouble(mag) }
                        dispatchEvent(onEnded ?? "simultaneousGestureEnd", node: node, session: session, detail: detail)
                    }
                    .map { _ in () }
            )
        }
        #endif

        // General dynamic composition so any simultaneous gesture pair or nested chain preserves `second`.
        let composed = buildValueGesture(.simultaneous(first: first, second: second))
        return AnyGesture(
            composed
                .onChanged { payload in
                    dispatchEvent(onChanged ?? "simultaneousGesture", node: node, session: session, detail: payload.toDetailDictionary())
                }
                .onEnded { payload in
                    dispatchEvent(onEnded ?? "simultaneousGestureEnd", node: node, session: session, detail: payload.toDetailDictionary())
                }
                .map { _ in () }
        )
    }

    @MainActor
    private func makeExclusiveGesture(first: BaseGesture, second: BaseGesture, node: FyreNode, session: FyreTabSession) -> AnyGesture<Void> {
        if case .tap(let count) = first,
           case .longPress(let duration, let maxDistance) = second {
            let safeDuration = Self.finiteDouble(duration)
            let gesture = TapGesture(count: count)
                .exclusively(before: makeLongPressGesture(minimumDuration: duration, maximumDistance: maxDistance))
            return AnyGesture(
                gesture
                    .onEnded { value in
                        switch value {
                        case .first:
                            dispatchEvent(onEnded ?? "exclusiveGesture", node: node, session: session, detail: ["gesture": "tap", "count": count])
                        case .second:
                            dispatchEvent(onEnded ?? "exclusiveGesture", node: node, session: session, detail: ["gesture": "longPress", "duration": safeDuration])
                        }
                    }
                    .map { _ in () }
            )
        }

        if case .longPress(let duration, let maxDistance) = first,
           case .tap(let count) = second {
            let safeDuration = Self.finiteDouble(duration)
            let gesture = makeLongPressGesture(minimumDuration: duration, maximumDistance: maxDistance)
                .exclusively(before: TapGesture(count: count))
            return AnyGesture(
                gesture
                    .onEnded { value in
                        switch value {
                        case .first:
                            dispatchEvent(onEnded ?? "exclusiveGesture", node: node, session: session, detail: ["gesture": "longPress", "duration": safeDuration])
                        case .second:
                            dispatchEvent(onEnded ?? "exclusiveGesture", node: node, session: session, detail: ["gesture": "tap", "count": count])
                        }
                    }
                    .map { _ in () }
            )
        }

        // General dynamic composition so any exclusive gesture pair or nested chain preserves `second`.
        let composed = buildValueGesture(.exclusive(first: first, second: second))
        if let onChanged {
            return AnyGesture(
                composed
                    .onChanged { payload in
                        dispatchEvent(onChanged, node: node, session: session, detail: payload.toDetailDictionary())
                    }
                    .onEnded { payload in
                        dispatchEvent(onEnded ?? "exclusiveGesture", node: node, session: session, detail: payload.toDetailDictionary())
                    }
                    .map { _ in () }
            )
        }
        return AnyGesture(
            composed
                .onEnded { payload in
                    dispatchEvent(onEnded ?? "exclusiveGesture", node: node, session: session, detail: payload.toDetailDictionary())
                }
                .map { _ in () }
        )
    }

    private func makeLongPressGesture(minimumDuration: Double, maximumDistance: CGFloat) -> LongPressGesture {
        #if os(tvOS)
        return LongPressGesture(minimumDuration: minimumDuration)
        #else
        return LongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance)
        #endif
    }

    #if os(tvOS) || os(watchOS)
    @MainActor
    private func makeUnsupportedGesture() -> AnyGesture<Void> {
        AnyGesture(
            LongPressGesture(minimumDuration: .greatestFiniteMagnitude)
                .map { _ in () }
        )
    }
    #endif

    // MARK: - Event Dispatch

    @MainActor
    private func dispatchEvent(_ eventName: String, node: FyreNode, session: FyreTabSession, detail: [String: Any]) {
        session.dispatchCustomEvent(node.id, name: eventName, detail: detail)
    }
}
