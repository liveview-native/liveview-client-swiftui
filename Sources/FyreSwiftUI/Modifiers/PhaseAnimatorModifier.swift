import SwiftUI
import FyreBridge

/// Declarative multi-phase choreography backed by SwiftUI's `PhaseAnimator`.
///
/// ## Examples
/// * `phaseAnimator(.float)` — continuous gentle levitation + subtle tilt
/// * `phaseAnimator(.heartbeat)` — double-beat scale/glow cadence
/// * `phaseAnimator(.breatheGlow)` — smooth breathing scale + hue shift
/// * `phaseAnimator(.orbit)` — 4-quadrant orbital float + spin
/// * `phaseAnimator(.tilt3D)` — subtle 3D perspective float
/// * `phaseAnimator(.pulse, trigger: step)` — trigger multi-phase sequence when `step` attribute changes
/// * `phaseAnimator(phases: [phase(scale: 1.0, opacity: 0.7), phase(scale: 1.08, opacity: 1.0, offsetY: -8, animation: .spring(duration: 0.4, bounce: 0.35))], trigger: step)`
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum PhaseAnimatorModifier: @unchecked Sendable {
    /// Minimum number of custom phases required for a declarative phase animation.
    public static let minCustomPhases = 2

    /// Maximum number of custom phases permitted in a single animation.
    public static let maxCustomPhases = 32

    public enum Preset: String, Sendable, Equatable, CaseIterable {
        case pulse
        case float
        case heartbeat
        case orbit
        case breatheGlow
        case tilt3D
    }

    /// A single declarative phase state in a custom `phaseAnimator(phases: [...])`.
    public struct PhaseStep: Sendable, Equatable {
        public let scaleX: CGFloat
        public let scaleY: CGFloat
        public let opacity: Double
        public let offsetX: CGFloat
        public let offsetY: CGFloat
        public let rotation: Double
        public let rotation3DY: Double
        public let blur: CGFloat
        public let hueRotation: Double
        public let animation: Animation?

        public init(
            scaleX: CGFloat = 1.0,
            scaleY: CGFloat = 1.0,
            opacity: Double = 1.0,
            offsetX: CGFloat = 0.0,
            offsetY: CGFloat = 0.0,
            rotation: Double = 0.0,
            rotation3DY: Double = 0.0,
            blur: CGFloat = 0.0,
            hueRotation: Double = 0.0,
            animation: Animation? = .default
        ) {
            self.scaleX = scaleX
            self.scaleY = scaleY
            self.opacity = opacity
            self.offsetX = offsetX
            self.offsetY = offsetY
            self.rotation = rotation
            self.rotation3DY = rotation3DY
            self.blur = blur
            self.hueRotation = hueRotation
            self.animation = animation
        }
    }

    case continuous(Preset)
    case triggered(Preset, triggerAttribute: String)
    case customContinuous([PhaseStep])
    case customTriggered([PhaseStep], triggerAttribute: String)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension PhaseAnimatorModifier: RuntimeViewModifier {
    public static var baseName: String { "phaseAnimator" }

    public init(syntax: ModifierCall) throws {
        if let phasesArg = syntax.argument(named: "phases") {
            try syntax.validateArguments(
                allowedLabels: ["phases", "trigger"],
                maxUnlabeled: 0,
                modifier: "PhaseAnimatorModifier"
            )

            let steps = try Self.parsePhaseSteps(phasesArg.expression)
            if let triggerAttribute = try Self.parseOptionalTrigger(from: syntax) {
                self = .customTriggered(steps, triggerAttribute: triggerAttribute)
            } else {
                self = .customContinuous(steps)
            }
            return
        }

        try syntax.validateArguments(
            allowedLabels: ["trigger"],
            maxUnlabeled: 1,
            modifier: "PhaseAnimatorModifier"
        )

        guard let presetArg = syntax.unlabeledArgument(at: 0),
              let presetName = presetArg.expression.memberName(allowingBase: "PhaseAnimatorPreset"),
              let preset = Preset(rawValue: presetName) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "preset",
                reason: "expected .pulse, .float, .heartbeat, .orbit, .breatheGlow, .tilt3D, or phases: [...]"
            )
        }

        if let triggerAttribute = try Self.parseOptionalTrigger(from: syntax) {
            self = .triggered(preset, triggerAttribute: triggerAttribute)
        } else {
            self = .continuous(preset)
        }
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .continuous(let preset):
            PhaseAnimatorContinuousBody(preset: preset, content: _content)
        case .triggered(let preset, let triggerAttribute):
            PhaseAnimatorTriggeredBody(preset: preset, triggerAttribute: triggerAttribute, content: _content)
        case .customContinuous(let phases):
            CustomPhaseAnimatorContinuousBody(phases: phases, content: _content)
        case .customTriggered(let phases, let triggerAttribute):
            CustomPhaseAnimatorTriggeredBody(phases: phases, triggerAttribute: triggerAttribute, content: _content)
        }
    }

    // MARK: - Parsing Helpers

    private static func parseOptionalTrigger(from syntax: ModifierCall) throws -> String? {
        guard let triggerArg = syntax.argument(named: "trigger") else {
            return nil
        }
        if let binding = NodeBinding<String>(syntax: triggerArg.expression) {
            return binding.attributeName
        } else if let ident = triggerArg.expression.identifierName {
            return ident
        } else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "trigger",
                reason: "expected an attribute identifier or $binding"
            )
        }
    }

    private static func parsePhaseSteps(_ expr: ModifierExpr) throws -> [PhaseStep] {
        guard case .array(let elements) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "phases",
                reason: "expected an array of phase(...) descriptors"
            )
        }

        guard elements.count >= minCustomPhases else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "phases",
                reason: "phases array must contain at least \(minCustomPhases) phases"
            )
        }

        guard elements.count <= maxCustomPhases else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "phases",
                reason: "phases count \(elements.count) exceeds maximum of \(maxCustomPhases)"
            )
        }

        return try elements.map { try parsePhaseStep($0) }
    }

    private static func parsePhaseStep(_ expr: ModifierExpr) throws -> PhaseStep {
        guard case .call(let call) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "phases",
                reason: "expected phase(...) call, found '\(expr.boundedDescription())'"
            )
        }

        let isPhaseCall = call.callee.identifierName == "phase"
            || call.callee.memberName(allowingBase: "PhaseStep") == "phase"
            || call.isInitializerCall(for: ["Phase", "PhaseStep"], allowImplicitInit: false)
        guard isPhaseCall else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
                argument: "phases",
                reason: "expected phase(...) call, found '\(call.boundedDescription())'"
            )
        }

        try call.validateArguments(
            allowedLabels: [
                "scale",
                "scaleX",
                "scaleY",
                "opacity",
                "offsetX",
                "offsetY",
                "rotation",
                "rotation3DY",
                "blur",
                "hueRotation",
                "animation",
            ],
            maxUnlabeled: 0,
            modifier: "PhaseAnimatorModifier"
        )

        let uniformScale = try parseOptionalNonNegativeCGFloat(call.argument(named: "scale"), argument: "scale")
        let explicitScaleX = try parseOptionalNonNegativeCGFloat(call.argument(named: "scaleX"), argument: "scaleX")
        let explicitScaleY = try parseOptionalNonNegativeCGFloat(call.argument(named: "scaleY"), argument: "scaleY")
        let opacity = try parseOptionalClampedOpacity(call.argument(named: "opacity"), argument: "opacity") ?? 1.0
        let offsetX = try parseOptionalFiniteCGFloat(call.argument(named: "offsetX"), argument: "offsetX") ?? 0.0
        let offsetY = try parseOptionalFiniteCGFloat(call.argument(named: "offsetY"), argument: "offsetY") ?? 0.0
        let rotation = try parseOptionalDegrees(call.argument(named: "rotation"), argument: "rotation") ?? 0.0
        let rotation3DY = try parseOptionalDegrees(call.argument(named: "rotation3DY"), argument: "rotation3DY") ?? 0.0
        let blur = try parseOptionalNonNegativeCGFloat(call.argument(named: "blur"), argument: "blur") ?? 0.0
        let hueRotation = try parseOptionalDegrees(call.argument(named: "hueRotation"), argument: "hueRotation") ?? 0.0

        let animation: Animation?
        if let animationArg = call.argument(named: "animation") {
            if animationArg.expression.isNil {
                animation = nil
            } else if let parsed = Animation(syntax: animationArg.expression) {
                animation = parsed
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "PhaseAnimatorModifier",
                    argument: "animation",
                    reason: "could not parse '\(animationArg.expression.boundedDescription())' as Animation"
                )
            }
        } else {
            animation = .default
        }

        return PhaseStep(
            scaleX: explicitScaleX ?? uniformScale ?? 1.0,
            scaleY: explicitScaleY ?? uniformScale ?? 1.0,
            opacity: opacity,
            offsetX: offsetX,
            offsetY: offsetY,
            rotation: rotation,
            rotation3DY: rotation3DY,
            blur: blur,
            hueRotation: hueRotation,
            animation: animation
        )
    }

    private static func parseOptionalFiniteCGFloat(_ arg: ModifierArgument?, argument: String) throws -> CGFloat? {
        guard let arg else { return nil }
        guard let value = CGFloat(finiteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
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
                modifier: "PhaseAnimatorModifier",
                argument: argument,
                reason: "expected finite non-negative numeric value"
            )
        }
        return value
    }

    private static func parseOptionalClampedOpacity(_ arg: ModifierArgument?, argument: String) throws -> Double? {
        guard let arg else { return nil }
        guard let value = Double(finiteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PhaseAnimatorModifier",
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
            modifier: "PhaseAnimatorModifier",
            argument: argument,
            reason: "expected finite angle in degrees or Angle expression"
        )
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct CustomPhaseAnimatorContinuousBody<Content: View>: View {
    let phases: [PhaseAnimatorModifier.PhaseStep]
    let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reduced = reduceMotion
        let hasOpacityVariation = phases.contains { $0.opacity != phases[0].opacity }

        content.phaseAnimator(Array(0..<phases.count)) { view, phaseIndex in
            CustomPhaseStyleApplier.apply(
                phases: phases,
                phaseIndex: phaseIndex,
                hasOpacityVariation: hasOpacityVariation,
                reduceMotion: reduced,
                to: view
            )
        } animation: { phaseIndex in
            phases.indices.contains(phaseIndex) ? phases[phaseIndex].animation : .default
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct CustomPhaseAnimatorTriggeredBody<Content: View>: View {
    let phases: [PhaseAnimatorModifier.PhaseStep]
    let triggerAttribute: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let triggerValue = activeNode?.attributes[triggerAttribute] ?? ""
        let reduced = reduceMotion
        let hasOpacityVariation = phases.contains { $0.opacity != phases[0].opacity }

        content.phaseAnimator(Array(0..<phases.count), trigger: triggerValue) { view, phaseIndex in
            CustomPhaseStyleApplier.apply(
                phases: phases,
                phaseIndex: phaseIndex,
                hasOpacityVariation: hasOpacityVariation,
                reduceMotion: reduced,
                to: view
            )
        } animation: { phaseIndex in
            phases.indices.contains(phaseIndex) ? phases[phaseIndex].animation : .default
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private enum CustomPhaseStyleApplier {
    @MainActor @ViewBuilder
    static func apply<V: View>(
        phases: [PhaseAnimatorModifier.PhaseStep],
        phaseIndex: Int,
        hasOpacityVariation: Bool,
        reduceMotion: Bool,
        to view: V
    ) -> some View {
        let step = phases.indices.contains(phaseIndex) ? phases[phaseIndex] : PhaseAnimatorModifier.PhaseStep()
        if reduceMotion {
            let reducedOpacity = hasOpacityVariation
                ? max(0.45, step.opacity)
                : (phaseIndex == 0 ? 1.0 : 0.72)
            view
                .hueRotation(.degrees(step.hueRotation))
                .opacity(reducedOpacity)
        } else {
            #if os(visionOS)
            view
                .scaleEffect(x: step.scaleX, y: step.scaleY)
                .rotationEffect(.degrees(step.rotation))
                .rotation3DEffect(.degrees(step.rotation3DY), axis: (x: 0, y: 1, z: 0))
                .offset(x: step.offsetX, y: step.offsetY)
                .blur(radius: step.blur)
                .hueRotation(.degrees(step.hueRotation))
                .opacity(step.opacity)
            #else
            view
                .scaleEffect(x: step.scaleX, y: step.scaleY)
                .rotationEffect(.degrees(step.rotation))
                .rotation3DEffect(.degrees(step.rotation3DY), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .offset(x: step.offsetX, y: step.offsetY)
                .blur(radius: step.blur)
                .hueRotation(.degrees(step.hueRotation))
                .opacity(step.opacity)
            #endif
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct PhaseAnimatorContinuousBody<Content: View>: View {
    let preset: PhaseAnimatorModifier.Preset
    let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content.phaseAnimator(Self.phases(for: preset)) { view, phase in
            PhaseAnimatorStyleApplier.apply(preset: preset, phase: phase, reduceMotion: reduceMotion, to: view)
        } animation: { phase in
            PhaseAnimatorStyleApplier.animation(for: preset, phase: phase)
        }
    }

    static func phases(for preset: PhaseAnimatorModifier.Preset) -> [Int] {
        switch preset {
        case .pulse, .float, .breatheGlow:
            return [0, 1]
        case .heartbeat, .orbit, .tilt3D:
            return [0, 1, 2, 3]
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct PhaseAnimatorTriggeredBody<Content: View>: View {
    let preset: PhaseAnimatorModifier.Preset
    let triggerAttribute: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let triggerValue = activeNode?.attributes[triggerAttribute] ?? ""
        content.phaseAnimator(PhaseAnimatorContinuousBody<Content>.phases(for: preset), trigger: triggerValue) { view, phase in
            PhaseAnimatorStyleApplier.apply(preset: preset, phase: phase, reduceMotion: reduceMotion, to: view)
        } animation: { phase in
            PhaseAnimatorStyleApplier.animation(for: preset, phase: phase)
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private enum PhaseAnimatorStyleApplier {
    @MainActor @ViewBuilder
    static func apply<V: View>(
        preset: PhaseAnimatorModifier.Preset,
        phase: Int,
        reduceMotion: Bool,
        to view: V
    ) -> some View {
        if reduceMotion {
            view.opacity(phase == 0 ? 1.0 : 0.72)
        } else {
            switch preset {
            case .pulse:
                view
                    .scaleEffect(phase == 1 ? 1.12 : 0.96)
                    .opacity(phase == 1 ? 1.0 : 0.78)

            case .float:
                view
                    .offset(y: phase == 1 ? -9 : 5)
                    .scaleEffect(phase == 1 ? 1.04 : 0.98)

            case .heartbeat:
                let scale: CGFloat = switch phase {
                case 1: 1.22
                case 2: 0.94
                case 3: 1.14
                default: 1.0
                }
                view.scaleEffect(scale)

            case .orbit:
                let dx: CGFloat = switch phase {
                case 1: 10
                case 2: 0
                case 3: -10
                default: 0
                }
                let dy: CGFloat = switch phase {
                case 0: -8
                case 2: 8
                default: 0
                }
                let angle: Double = Double(phase) * 90.0
                view
                    .offset(x: dx, y: dy)
                    .rotationEffect(.degrees(angle))

            case .breatheGlow:
                view
                    .scaleEffect(phase == 1 ? 1.08 : 0.94)
                    .hueRotation(.degrees(phase == 1 ? 32 : 0))
                    .opacity(phase == 1 ? 1.0 : 0.84)

            case .tilt3D:
                let yDeg: Double = switch phase {
                case 1: 18
                case 2: 0
                case 3: -18
                default: 0
                }
                let xDeg: Double = switch phase {
                case 1: 8
                case 2: -8
                case 3: 6
                default: 0
                }
                #if os(visionOS)
                view
                    .rotation3DEffect(.degrees(yDeg), axis: (x: 0, y: 1, z: 0))
                    .rotation3DEffect(.degrees(xDeg), axis: (x: 1, y: 0, z: 0))
                #else
                view
                    .rotation3DEffect(.degrees(yDeg), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                    .rotation3DEffect(.degrees(xDeg), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                #endif
            }
        }
    }

    static func animation(for preset: PhaseAnimatorModifier.Preset, phase: Int) -> Animation {
        switch preset {
        case .pulse:
            return .easeInOut(duration: 0.95)
        case .float:
            return .easeInOut(duration: 1.6)
        case .heartbeat:
            switch phase {
            case 1: return .spring(duration: 0.18, bounce: 0.45)
            case 2: return .easeIn(duration: 0.14)
            case 3: return .spring(duration: 0.2, bounce: 0.35)
            default: return .easeOut(duration: 0.7)
            }
        case .orbit:
            return .easeInOut(duration: 0.7)
        case .breatheGlow:
            return .easeInOut(duration: 1.8)
        case .tilt3D:
            return .smooth(duration: 1.1)
        }
    }
}
