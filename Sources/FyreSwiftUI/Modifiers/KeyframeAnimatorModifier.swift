import SwiftUI
import FyreBridge

/// Declarative multi-track keyframe animation backed by SwiftUI's `KeyframeAnimator`.
///
/// Independently animates X/Y translation, squash-and-stretch X/Y scale, 2D rotation,
/// 3D Y-axis rotation, and opacity using `SpringKeyframe`, `CubicKeyframe`,
/// `LinearKeyframe`, and `MoveKeyframe`.
///
/// ## Examples
/// * `keyframeAnimator(.jellyBounce, trigger: bounceTick)`
/// * `keyframeAnimator(.shakeError, trigger: shakeTick)`
/// * `keyframeAnimator(.cardFlip3D, trigger: flipTick)`
/// * `keyframeAnimator(.elasticPop, trigger: popTick)`
/// * `keyframeAnimator(.rocketLaunch, trigger: launchTick)`
/// * `keyframeAnimator(.jellyBounce, repeating: true)`
/// * `keyframeAnimator(keyframes: [keyframe(offsetY: -24, scaleX: 1.12, scaleY: 0.9, duration: 0.18, curve: .spring(duration: 0.2, bounce: 0.4)), keyframe(offsetY: 0, scale: 1.0, duration: 0.25, curve: .cubic)], trigger: tick)`
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum KeyframeAnimatorModifier: @unchecked Sendable {
    /// Maximum number of custom keyframe steps permitted in a single animation.
    public static let maxCustomKeyframes = 32

    /// Default duration used for non-`.move` keyframe steps when `duration:` is omitted.
    public static let defaultStepDuration: Double = 0.3

    public enum Preset: String, Sendable, Equatable, CaseIterable {
        case jellyBounce
        case shakeError
        case cardFlip3D
        case elasticPop
        case rocketLaunch
    }

    /// Interpolation curve for a single custom keyframe step.
    public enum KeyframeCurve: Sendable, Equatable {
        case linear
        case cubic
        case move
        case spring(duration: Double, bounce: Double)
    }

    /// A single declarative keyframe step across the 7 supported animation tracks.
    public struct KeyframeStep: Sendable, Equatable {
        public let offsetX: CGFloat?
        public let offsetY: CGFloat?
        public let scaleX: CGFloat?
        public let scaleY: CGFloat?
        public let rotation: Double?
        public let rotation3DY: Double?
        public let opacity: Double?
        public let duration: Double?
        public let curve: KeyframeCurve

        public init(
            offsetX: CGFloat? = nil,
            offsetY: CGFloat? = nil,
            scaleX: CGFloat? = nil,
            scaleY: CGFloat? = nil,
            rotation: Double? = nil,
            rotation3DY: Double? = nil,
            opacity: Double? = nil,
            duration: Double? = nil,
            curve: KeyframeCurve = .cubic
        ) {
            self.offsetX = offsetX
            self.offsetY = offsetY
            self.scaleX = scaleX
            self.scaleY = scaleY
            self.rotation = rotation
            self.rotation3DY = rotation3DY
            self.opacity = opacity
            self.duration = duration
            self.curve = curve
        }
    }

    case triggered(Preset, triggerAttribute: String)
    case repeating(Preset, isRepeating: Bool)
    case customTriggered([KeyframeStep], triggerAttribute: String)
    case customRepeating([KeyframeStep], isRepeating: Bool)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension KeyframeAnimatorModifier: RuntimeViewModifier {
    public static var baseName: String { "keyframeAnimator" }

    public init(syntax: ModifierCall) throws {
        if let keyframesArg = syntax.argument(named: "keyframes") {
            try syntax.validateArguments(
                allowedLabels: ["keyframes", "trigger", "repeating"],
                maxUnlabeled: 0,
                modifier: "KeyframeAnimatorModifier"
            )

            let steps = try Self.parseKeyframeSteps(keyframesArg.expression)
            let playback = try Self.parsePlaybackMode(from: syntax)
            switch playback {
            case .triggered(let attribute):
                self = .customTriggered(steps, triggerAttribute: attribute)
            case .repeating(let isRepeating):
                self = .customRepeating(steps, isRepeating: isRepeating)
            }
            return
        }

        try syntax.validateArguments(
            allowedLabels: ["trigger", "repeating"],
            maxUnlabeled: 1,
            modifier: "KeyframeAnimatorModifier"
        )

        guard let presetArg = syntax.unlabeledArgument(at: 0),
              let presetName = presetArg.expression.memberName(allowingBase: "KeyframeAnimatorPreset"),
              let preset = Preset(rawValue: presetName) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: "preset",
                reason: "expected .jellyBounce, .shakeError, .cardFlip3D, .elasticPop, .rocketLaunch, or keyframes: [...]"
            )
        }

        let playback = try Self.parsePlaybackMode(from: syntax)
        switch playback {
        case .triggered(let attribute):
            self = .triggered(preset, triggerAttribute: attribute)
        case .repeating(let isRepeating):
            self = .repeating(preset, isRepeating: isRepeating)
        }
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .triggered(let preset, let triggerAttribute):
            KeyframeTriggeredBody(preset: preset, triggerAttribute: triggerAttribute, content: _content)
        case .repeating(let preset, let isRepeating):
            KeyframeRepeatingBody(preset: preset, isRepeating: isRepeating, content: _content)
        case .customTriggered(let steps, let triggerAttribute):
            CustomKeyframeTriggeredBody(steps: steps, triggerAttribute: triggerAttribute, content: _content)
        case .customRepeating(let steps, let isRepeating):
            CustomKeyframeRepeatingBody(steps: steps, isRepeating: isRepeating, content: _content)
        }
    }

    // MARK: - Parsing Helpers

    private enum PlaybackMode {
        case triggered(String)
        case repeating(Bool)
    }

    private static func parsePlaybackMode(from syntax: ModifierCall) throws -> PlaybackMode {
        let triggerArg = syntax.argument(named: "trigger")
        let repeatingArg = syntax.argument(named: "repeating")

        if triggerArg != nil && repeatingArg != nil {
            throw ModifierParseError.invalidArguments(
                modifier: "KeyframeAnimatorModifier",
                variant: "keyframeAnimator",
                expectedTypes: "specify either trigger or repeating, not both"
            )
        }

        if let triggerArg {
            if let binding = NodeBinding<String>(syntax: triggerArg.expression) {
                return .triggered(binding.attributeName)
            } else if let ident = triggerArg.expression.identifierName {
                return .triggered(ident)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "KeyframeAnimatorModifier",
                    argument: "trigger",
                    reason: "expected an attribute identifier or $binding"
                )
            }
        }

        if let repeatingArg {
            guard let isRepeating = Bool(syntax: repeatingArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "KeyframeAnimatorModifier",
                    argument: "repeating",
                    reason: "expected Bool literal"
                )
            }
            return .repeating(isRepeating)
        }

        return .repeating(true)
    }

    private static func parseKeyframeSteps(_ expr: ModifierExpr) throws -> [KeyframeStep] {
        guard case .array(let elements) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: "keyframes",
                reason: "expected an array of keyframe(...) descriptors"
            )
        }

        guard !elements.isEmpty else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: "keyframes",
                reason: "keyframes array must not be empty"
            )
        }

        guard elements.count <= maxCustomKeyframes else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: "keyframes",
                reason: "keyframes count \(elements.count) exceeds maximum of \(maxCustomKeyframes)"
            )
        }

        return try elements.map { try parseKeyframeStep($0) }
    }

    private static func parseKeyframeStep(_ expr: ModifierExpr) throws -> KeyframeStep {
        guard case .call(let call) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: "keyframes",
                reason: "expected keyframe(...) call, found '\(expr.boundedDescription())'"
            )
        }

        let isKeyframeCall = call.callee.identifierName == "keyframe"
            || call.callee.memberName(allowingBase: "KeyframeStep") == "keyframe"
            || call.isInitializerCall(for: ["Keyframe", "KeyframeStep"], allowImplicitInit: false)
        guard isKeyframeCall else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: "keyframes",
                reason: "expected keyframe(...) call, found '\(call.boundedDescription())'"
            )
        }

        try call.validateArguments(
            allowedLabels: [
                "offsetX",
                "offsetY",
                "scale",
                "scaleX",
                "scaleY",
                "rotation",
                "rotation3DY",
                "opacity",
                "duration",
                "curve",
            ],
            maxUnlabeled: 0,
            modifier: "KeyframeAnimatorModifier"
        )

        let offsetX = try parseOptionalFiniteCGFloat(call.argument(named: "offsetX"), argument: "offsetX")
        let offsetY = try parseOptionalFiniteCGFloat(call.argument(named: "offsetY"), argument: "offsetY")
        let uniformScale = try parseOptionalNonNegativeCGFloat(call.argument(named: "scale"), argument: "scale")
        let explicitScaleX = try parseOptionalNonNegativeCGFloat(call.argument(named: "scaleX"), argument: "scaleX")
        let explicitScaleY = try parseOptionalNonNegativeCGFloat(call.argument(named: "scaleY"), argument: "scaleY")
        let rotation = try parseOptionalDegrees(call.argument(named: "rotation"), argument: "rotation")
        let rotation3DY = try parseOptionalDegrees(call.argument(named: "rotation3DY"), argument: "rotation3DY")
        let opacity = try parseOptionalClampedOpacity(call.argument(named: "opacity"), argument: "opacity")
        let duration = try parseOptionalPositiveDouble(call.argument(named: "duration"), argument: "duration")

        let curve: KeyframeCurve
        if let curveArg = call.argument(named: "curve") {
            guard let parsedCurve = parseCurve(curveArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "KeyframeAnimatorModifier",
                    argument: "curve",
                    reason: "expected .linear, .cubic, .move, or .spring(duration:bounce:)"
                )
            }
            curve = parsedCurve
        } else {
            curve = .cubic
        }

        return KeyframeStep(
            offsetX: offsetX,
            offsetY: offsetY,
            scaleX: explicitScaleX ?? uniformScale,
            scaleY: explicitScaleY ?? uniformScale,
            rotation: rotation,
            rotation3DY: rotation3DY,
            opacity: opacity,
            duration: duration,
            curve: curve
        )
    }

    private static func parseOptionalFiniteCGFloat(_ arg: ModifierArgument?, argument: String) throws -> CGFloat? {
        guard let arg else { return nil }
        guard let value = CGFloat(finiteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: argument,
                reason: "expected finite numeric value"
            )
        }
        return value
    }

    private static func parseOptionalNonNegativeCGFloat(_ arg: ModifierArgument?, argument: String) throws -> CGFloat? {
        guard let arg else { return nil }
        guard let value = CGFloat(nonNegativeFiniteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: argument,
                reason: "expected finite non-negative numeric value"
            )
        }
        return value
    }

    private static func parseOptionalPositiveDouble(_ arg: ModifierArgument?, argument: String) throws -> Double? {
        guard let arg else { return nil }
        guard let value = Double(positiveFiniteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: argument,
                reason: "expected strictly positive finite duration"
            )
        }
        return value
    }

    private static func parseOptionalClampedOpacity(_ arg: ModifierArgument?, argument: String) throws -> Double? {
        guard let arg else { return nil }
        guard let value = Double(finiteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "KeyframeAnimatorModifier",
                argument: argument,
                reason: "expected finite opacity value"
            )
        }
        return min(1.0, max(0.0, value))
    }

    private static func parseOptionalDegrees(_ arg: ModifierArgument?, argument: String) throws -> Double? {
        guard let arg else { return nil }
        if let value = Double(finiteSyntax: arg.expression) {
            return value
        }
        if let angle = Angle(syntax: arg.expression), angle.degrees.isFinite {
            return angle.degrees
        }
        throw ModifierParseError.invalidArgumentValue(
            modifier: "KeyframeAnimatorModifier",
            argument: argument,
            reason: "expected finite angle in degrees or Angle expression"
        )
    }

    private static func parseCurve(_ expr: ModifierExpr) -> KeyframeCurve? {
        if let name = expr.memberName(allowingBase: "KeyframeCurve") {
            switch name {
            case "linear":
                return .linear
            case "cubic":
                return .cubic
            case "move":
                return .move
            case "spring":
                return .spring(duration: 0.5, bounce: 0.0)
            case "bouncy":
                return .spring(duration: 0.5, bounce: 0.3)
            case "smooth":
                return .spring(duration: 0.5, bounce: 0.0)
            case "snappy":
                return .spring(duration: 0.5, bounce: 0.15)
            default:
                return nil
            }
        }

        if let springPreset = expr.memberName(allowingBase: "Spring") {
            switch springPreset {
            case "bouncy":
                return .spring(duration: 0.5, bounce: 0.3)
            case "smooth":
                return .spring(duration: 0.5, bounce: 0.0)
            case "snappy":
                return .spring(duration: 0.5, bounce: 0.15)
            default:
                return nil
            }
        }

        guard case .call(let call) = expr else {
            return nil
        }

        let isSpringCall = call.callee.memberName(allowingBase: "KeyframeCurve") == "spring"
            || call.isInitializerCall(for: "Spring", allowImplicitInit: false)
        if isSpringCall {
            guard (try? call.validateArguments(
                allowedLabels: ["duration", "bounce"],
                maxUnlabeled: 0,
                modifier: "KeyframeAnimatorModifier"
            )) != nil else {
                return nil
            }

            let duration: Double
            if let durationArg = call.argument(named: "duration") {
                guard let parsed = Double(positiveFiniteSyntax: durationArg.expression) else {
                    return nil
                }
                duration = parsed
            } else {
                duration = 0.5
            }

            let bounce: Double
            if let bounceArg = call.argument(named: "bounce") {
                guard let parsed = Double(finiteSyntax: bounceArg.expression) else {
                    return nil
                }
                bounce = parsed
            } else {
                bounce = 0.0
            }

            return .spring(duration: duration, bounce: bounce)
        }

        if let presetName = call.callee.memberName(allowingBases: ["KeyframeCurve", "Spring"]),
           presetName == "bouncy" || presetName == "smooth" || presetName == "snappy" {
            guard (try? call.validateArguments(
                allowedLabels: ["duration", "extraBounce"],
                maxUnlabeled: 0,
                modifier: "KeyframeAnimatorModifier"
            )) != nil else {
                return nil
            }

            let duration: Double
            if let durationArg = call.argument(named: "duration") {
                guard let parsed = Double(positiveFiniteSyntax: durationArg.expression) else {
                    return nil
                }
                duration = parsed
            } else {
                duration = 0.5
            }

            let extraBounce: Double
            if let extraBounceArg = call.argument(named: "extraBounce") {
                guard let parsed = Double(finiteSyntax: extraBounceArg.expression) else {
                    return nil
                }
                extraBounce = parsed
            } else {
                extraBounce = 0.0
            }

            let baseBounce: Double = switch presetName {
            case "bouncy": 0.3
            case "snappy": 0.15
            default: 0.0
            }
            return .spring(duration: duration, bounce: baseBounce + extraBounce)
        }

        return nil
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
internal struct FyreKeyframeValues: Sendable, Equatable {
    var offsetX: CGFloat = 0
    var offsetY: CGFloat = 0
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1
    var rotationDegrees: Double = 0
    var rotation3DYDegrees: Double = 0
    var opacity: Double = 1
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct ResolvedKeyframeStep: Sendable {
    let offsetX: CGFloat
    let offsetY: CGFloat
    let scaleX: CGFloat
    let scaleY: CGFloat
    let rotationDegrees: Double
    let rotation3DYDegrees: Double
    let opacity: Double
    let duration: Double
    let curve: KeyframeAnimatorModifier.KeyframeCurve
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private func resolveCustomKeyframeSteps(
    _ steps: [KeyframeAnimatorModifier.KeyframeStep],
    reduceMotion: Bool
) -> [ResolvedKeyframeStep] {
    var current = FyreKeyframeValues()
    let hasExplicitOpacity = steps.contains { $0.opacity != nil }
    var resolved: [ResolvedKeyframeStep] = []
    resolved.reserveCapacity(steps.count)

    for (index, step) in steps.enumerated() {
        if let value = step.offsetX { current.offsetX = value }
        if let value = step.offsetY { current.offsetY = value }
        if let value = step.scaleX { current.scaleX = value }
        if let value = step.scaleY { current.scaleY = value }
        if let value = step.rotation { current.rotationDegrees = value }
        if let value = step.rotation3DY { current.rotation3DYDegrees = value }
        if let value = step.opacity { current.opacity = value }

        let resolvedDuration: Double
        if let explicitDuration = step.duration {
            resolvedDuration = explicitDuration
        } else if case .spring(let springDuration, _) = step.curve {
            resolvedDuration = springDuration
        } else {
            resolvedDuration = KeyframeAnimatorModifier.defaultStepDuration
        }

        let resolvedOpacity: Double
        if reduceMotion && !hasExplicitOpacity {
            if steps.count == 1 {
                resolvedOpacity = 0.72
            } else {
                resolvedOpacity = (index == steps.count - 1) ? 1.0 : 0.72
            }
        } else {
            resolvedOpacity = current.opacity
        }

        resolved.append(
            ResolvedKeyframeStep(
                offsetX: current.offsetX,
                offsetY: current.offsetY,
                scaleX: current.scaleX,
                scaleY: current.scaleY,
                rotationDegrees: current.rotationDegrees,
                rotation3DYDegrees: current.rotation3DYDegrees,
                opacity: resolvedOpacity,
                duration: resolvedDuration,
                curve: step.curve
            )
        )
    }

    return resolved
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
@KeyframeTrackContentBuilder<Value>
private func buildKeyframeTrackContent<Value: Animatable>(
    steps: [ResolvedKeyframeStep],
    value: (ResolvedKeyframeStep) -> Value
) -> some KeyframeTrackContent<Value> {
    for step in steps {
        let target = value(step)
        switch step.curve {
        case .linear:
            LinearKeyframe(target, duration: step.duration)
        case .cubic:
            CubicKeyframe(target, duration: step.duration)
        case .move:
            MoveKeyframe(target)
        case .spring(let springDuration, let bounce):
            SpringKeyframe(
                target,
                duration: step.duration,
                spring: Spring(duration: springDuration, bounce: bounce)
            )
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
@KeyframesBuilder<FyreKeyframeValues>
private func buildCustomKeyframes(steps: [ResolvedKeyframeStep]) -> some Keyframes<FyreKeyframeValues> {
    KeyframeTrack(\.offsetX) {
        buildKeyframeTrackContent(steps: steps, value: \.offsetX)
    }
    KeyframeTrack(\.offsetY) {
        buildKeyframeTrackContent(steps: steps, value: \.offsetY)
    }
    KeyframeTrack(\.scaleX) {
        buildKeyframeTrackContent(steps: steps, value: \.scaleX)
    }
    KeyframeTrack(\.scaleY) {
        buildKeyframeTrackContent(steps: steps, value: \.scaleY)
    }
    KeyframeTrack(\.rotationDegrees) {
        buildKeyframeTrackContent(steps: steps, value: \.rotationDegrees)
    }
    KeyframeTrack(\.rotation3DYDegrees) {
        buildKeyframeTrackContent(steps: steps, value: \.rotation3DYDegrees)
    }
    KeyframeTrack(\.opacity) {
        buildKeyframeTrackContent(steps: steps, value: \.opacity)
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension KeyframeAnimatorModifier {
    internal static func makeTimeline(
        steps: [KeyframeStep],
        reduceMotion: Bool = false
    ) -> KeyframeTimeline<FyreKeyframeValues> {
        let resolved = resolveCustomKeyframeSteps(steps, reduceMotion: reduceMotion)
        return KeyframeTimeline(initialValue: FyreKeyframeValues()) {
            buildCustomKeyframes(steps: resolved)
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct CustomKeyframeTriggeredBody: View {
    let steps: [KeyframeAnimatorModifier.KeyframeStep]
    let triggerAttribute: String
    let content: KeyframeAnimatorModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let triggerValue = activeNode?.attributes[triggerAttribute] ?? ""
        let reduced = reduceMotion
        let resolvedSteps = resolveCustomKeyframeSteps(steps, reduceMotion: reduced)

        content.keyframeAnimator(initialValue: FyreKeyframeValues(), trigger: triggerValue) { view, value in
            applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
        } keyframes: { _ in
            buildCustomKeyframes(steps: resolvedSteps)
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct CustomKeyframeRepeatingBody: View {
    let steps: [KeyframeAnimatorModifier.KeyframeStep]
    let isRepeating: Bool
    let content: KeyframeAnimatorModifier.Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reduced = reduceMotion
        let resolvedSteps = resolveCustomKeyframeSteps(steps, reduceMotion: reduced)

        content.keyframeAnimator(initialValue: FyreKeyframeValues(), repeating: isRepeating) { view, value in
            applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
        } keyframes: { _ in
            buildCustomKeyframes(steps: resolvedSteps)
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
@ViewBuilder
private func applyKeyframeTransform(
    to view: PlaceholderContentView<KeyframeAnimatorModifier.Content>,
    value: FyreKeyframeValues,
    reduceMotion: Bool
) -> some View {
    if reduceMotion {
        view.opacity(max(0.45, value.opacity))
    } else {
        #if os(visionOS)
        view
            .scaleEffect(x: value.scaleX, y: value.scaleY)
            .rotationEffect(.degrees(value.rotationDegrees))
            .rotation3DEffect(.degrees(value.rotation3DYDegrees), axis: (x: 0, y: 1, z: 0))
            .offset(x: value.offsetX, y: value.offsetY)
            .opacity(value.opacity)
        #else
        view
            .scaleEffect(x: value.scaleX, y: value.scaleY)
            .rotationEffect(.degrees(value.rotationDegrees))
            .rotation3DEffect(.degrees(value.rotation3DYDegrees), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .offset(x: value.offsetX, y: value.offsetY)
            .opacity(value.opacity)
        #endif
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct KeyframeTriggeredBody: View {
    let preset: KeyframeAnimatorModifier.Preset
    let triggerAttribute: String
    let content: KeyframeAnimatorModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let triggerValue = activeNode?.attributes[triggerAttribute] ?? ""
        let reduced = reduceMotion

        switch preset {
        case .jellyBounce:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), trigger: triggerValue) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.offsetY) {
                    CubicKeyframe(6, duration: 0.10)
                    SpringKeyframe(-34, duration: 0.24, spring: .bouncy)
                    SpringKeyframe(4, duration: 0.22, spring: .snappy)
                    SpringKeyframe(0, duration: 0.28, spring: .bouncy)
                }
                KeyframeTrack(\.scaleX) {
                    CubicKeyframe(1.24, duration: 0.10)
                    CubicKeyframe(0.84, duration: 0.18)
                    SpringKeyframe(1.16, duration: 0.20, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.36, spring: .bouncy)
                }
                KeyframeTrack(\.scaleY) {
                    CubicKeyframe(0.76, duration: 0.10)
                    CubicKeyframe(1.22, duration: 0.18)
                    SpringKeyframe(0.86, duration: 0.20, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.36, spring: .bouncy)
                }
            }

        case .shakeError:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), trigger: triggerValue) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.offsetX) {
                    LinearKeyframe(-16, duration: 0.06)
                    LinearKeyframe(16, duration: 0.08)
                    LinearKeyframe(-12, duration: 0.08)
                    LinearKeyframe(10, duration: 0.08)
                    LinearKeyframe(-5, duration: 0.07)
                    SpringKeyframe(0, duration: 0.15, spring: .snappy)
                }
                KeyframeTrack(\.rotationDegrees) {
                    LinearKeyframe(-5, duration: 0.06)
                    LinearKeyframe(5, duration: 0.08)
                    LinearKeyframe(-3.5, duration: 0.08)
                    LinearKeyframe(2.5, duration: 0.08)
                    SpringKeyframe(0, duration: 0.22, spring: .snappy)
                }
            }

        case .cardFlip3D:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), trigger: triggerValue) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.rotation3DYDegrees) {
                    CubicKeyframe(180, duration: 0.36)
                    SpringKeyframe(360, duration: 0.44, spring: .bouncy)
                }
                KeyframeTrack(\.scaleX) {
                    CubicKeyframe(1.10, duration: 0.30)
                    SpringKeyframe(1.0, duration: 0.50, spring: .smooth)
                }
                KeyframeTrack(\.scaleY) {
                    CubicKeyframe(1.10, duration: 0.30)
                    SpringKeyframe(1.0, duration: 0.50, spring: .smooth)
                }
            }

        case .elasticPop:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), trigger: triggerValue) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.scaleX) {
                    SpringKeyframe(1.36, duration: 0.16, spring: .bouncy)
                    SpringKeyframe(0.88, duration: 0.16, spring: .bouncy)
                    SpringKeyframe(1.12, duration: 0.16, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.26, spring: .smooth)
                }
                KeyframeTrack(\.scaleY) {
                    SpringKeyframe(1.36, duration: 0.16, spring: .bouncy)
                    SpringKeyframe(0.88, duration: 0.16, spring: .bouncy)
                    SpringKeyframe(1.12, duration: 0.16, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.26, spring: .smooth)
                }
                KeyframeTrack(\.rotationDegrees) {
                    CubicKeyframe(-12, duration: 0.14)
                    CubicKeyframe(10, duration: 0.18)
                    SpringKeyframe(0, duration: 0.42, spring: .bouncy)
                }
            }

        case .rocketLaunch:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), trigger: triggerValue) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.offsetY) {
                    CubicKeyframe(10, duration: 0.14)
                    CubicKeyframe(-42, duration: 0.24)
                    SpringKeyframe(0, duration: 0.48, spring: .bouncy)
                }
                KeyframeTrack(\.scaleX) {
                    CubicKeyframe(1.16, duration: 0.14)
                    CubicKeyframe(0.86, duration: 0.22)
                    SpringKeyframe(1.0, duration: 0.50, spring: .bouncy)
                }
                KeyframeTrack(\.scaleY) {
                    CubicKeyframe(0.84, duration: 0.14)
                    CubicKeyframe(1.24, duration: 0.22)
                    SpringKeyframe(1.0, duration: 0.50, spring: .bouncy)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(1.0, duration: 0.18)
                    CubicKeyframe(0.55, duration: 0.18)
                    CubicKeyframe(1.0, duration: 0.50)
                }
            }
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct KeyframeRepeatingBody: View {
    let preset: KeyframeAnimatorModifier.Preset
    let isRepeating: Bool
    let content: KeyframeAnimatorModifier.Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reduced = reduceMotion

        switch preset {
        case .jellyBounce:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), repeating: isRepeating) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.offsetY) {
                    CubicKeyframe(6, duration: 0.14)
                    SpringKeyframe(-28, duration: 0.28, spring: .bouncy)
                    SpringKeyframe(0, duration: 0.48, spring: .bouncy)
                }
                KeyframeTrack(\.scaleX) {
                    CubicKeyframe(1.20, duration: 0.14)
                    CubicKeyframe(0.88, duration: 0.24)
                    SpringKeyframe(1.0, duration: 0.52, spring: .bouncy)
                }
                KeyframeTrack(\.scaleY) {
                    CubicKeyframe(0.80, duration: 0.14)
                    CubicKeyframe(1.18, duration: 0.24)
                    SpringKeyframe(1.0, duration: 0.52, spring: .bouncy)
                }
            }

        case .shakeError:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), repeating: isRepeating) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.offsetX) {
                    LinearKeyframe(-14, duration: 0.08)
                    LinearKeyframe(14, duration: 0.10)
                    LinearKeyframe(-8, duration: 0.10)
                    SpringKeyframe(0, duration: 0.62, spring: .snappy)
                }
            }

        case .cardFlip3D:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), repeating: isRepeating) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.rotation3DYDegrees) {
                    CubicKeyframe(180, duration: 0.6)
                    SpringKeyframe(360, duration: 0.8, spring: .smooth)
                }
            }

        case .elasticPop:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), repeating: isRepeating) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.scaleX) {
                    SpringKeyframe(1.28, duration: 0.22, spring: .bouncy)
                    SpringKeyframe(0.92, duration: 0.22, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.56, spring: .smooth)
                }
                KeyframeTrack(\.scaleY) {
                    SpringKeyframe(1.28, duration: 0.22, spring: .bouncy)
                    SpringKeyframe(0.92, duration: 0.22, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.56, spring: .smooth)
                }
            }

        case .rocketLaunch:
            content.keyframeAnimator(initialValue: FyreKeyframeValues(), repeating: isRepeating) { view, value in
                applyKeyframeTransform(to: view, value: value, reduceMotion: reduced)
            } keyframes: { _ in
                KeyframeTrack(\.offsetY) {
                    CubicKeyframe(8, duration: 0.20)
                    CubicKeyframe(-34, duration: 0.30)
                    SpringKeyframe(0, duration: 0.70, spring: .bouncy)
                }
                KeyframeTrack(\.scaleY) {
                    CubicKeyframe(0.86, duration: 0.20)
                    CubicKeyframe(1.20, duration: 0.30)
                    SpringKeyframe(1.0, duration: 0.70, spring: .bouncy)
                }
            }
        }
    }
}
