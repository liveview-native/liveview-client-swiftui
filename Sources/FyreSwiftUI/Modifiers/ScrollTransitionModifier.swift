import SwiftUI

/// Modifier for applying declarative scroll transition effects backed by SwiftUI's `scrollTransition`.
///
/// Supports both the default built-in fade/scale/blur transition and fully customizable
/// symmetric or asymmetric (`topLeading` / `bottomTrailing`) visual effects without Swift closures.
///
/// ## Examples
/// * `scrollTransition()`
/// * `scrollTransition(.interactive)`
/// * `scrollTransition(.animated, axis: .horizontal)`
/// * `scrollTransition(opacity: 0.2, scale: 0.9)`
/// * `scrollTransition(.interactive, axis: .horizontal, opacity: 0.3, scale: 0.85, offsetY: 24, rotation: 8, blur: 4)`
/// * `scrollTransition(.interactive, topLeading: phase(opacity: 0.2, offsetY: -20), bottomTrailing: phase(opacity: 0.4, offsetY: 20, scale: 0.9))`
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum ScrollTransitionModifier: @unchecked Sendable {
    /// Visual effect values applied to a view in a scroll transition phase.
    public struct EffectValues: Sendable, Equatable {
        public static let identity = EffectValues()

        public let opacity: Double
        public let scaleX: CGFloat
        public let scaleY: CGFloat
        public let offsetX: CGFloat
        public let offsetY: CGFloat
        public let rotation: Double
        public let blur: CGFloat
        public let hueRotation: Double

        public init(
            opacity: Double = 1.0,
            scaleX: CGFloat = 1.0,
            scaleY: CGFloat = 1.0,
            offsetX: CGFloat = 0.0,
            offsetY: CGFloat = 0.0,
            rotation: Double = 0.0,
            blur: CGFloat = 0.0,
            hueRotation: Double = 0.0
        ) {
            self.opacity = opacity
            self.scaleX = scaleX
            self.scaleY = scaleY
            self.offsetX = offsetX
            self.offsetY = offsetY
            self.rotation = rotation
            self.blur = blur
            self.hueRotation = hueRotation
        }
    }

    /// Custom effect configuration: either symmetric across both off-screen edges
    /// or independently specified for `topLeading` and `bottomTrailing` phases.
    public enum TransitionEffect: Sendable, Equatable {
        case symmetric(EffectValues)
        case asymmetric(topLeading: EffectValues, bottomTrailing: EffectValues)
    }

    case scrollTransition(configuration: ScrollTransitionConfiguration, axis: Axis?)
    case customScrollTransition(
        configuration: ScrollTransitionConfiguration,
        axis: Axis?,
        effect: TransitionEffect
    )
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ScrollTransitionModifier: RuntimeViewModifier {
    public static var baseName: String { "scrollTransition" }

    private static let flatEffectLabels: Set<String> = [
        "opacity",
        "scale",
        "scaleX",
        "scaleY",
        "offsetX",
        "offsetY",
        "rotation",
        "blur",
        "hueRotation",
    ]

    private static let asymmetricLabels: Set<String> = [
        "topLeading",
        "bottomTrailing",
    ]

    public init(syntax: ModifierCall) throws {
        var allowedLabels: Set<String> = ["axis"]
        allowedLabels.formUnion(Self.flatEffectLabels)
        allowedLabels.formUnion(Self.asymmetricLabels)

        try syntax.validateArguments(
            allowedLabels: allowedLabels,
            maxUnlabeled: 1,
            modifier: "ScrollTransitionModifier"
        )

        let configuration: ScrollTransitionConfiguration = try syntax.parseDefaultUnlabeledArgument(
            at: 0,
            name: "configuration",
            default: .interactive,
            modifier: "ScrollTransitionModifier"
        )
        let axis: Axis? = try syntax.parseOptionalArgument(
            named: "axis",
            modifier: "ScrollTransitionModifier"
        )

        let hasFlatEffects = syntax.arguments.contains { arg in
            guard let label = arg.label else { return false }
            return Self.flatEffectLabels.contains(label)
        }
        let topLeadingArg = syntax.argument(named: "topLeading")
        let bottomTrailingArg = syntax.argument(named: "bottomTrailing")
        let hasAsymmetricEffects = topLeadingArg != nil || bottomTrailingArg != nil

        if hasFlatEffects && hasAsymmetricEffects {
            throw ModifierParseError.invalidArguments(
                modifier: "ScrollTransitionModifier",
                variant: "scrollTransition",
                expectedTypes: "specify either flat effect parameters or topLeading/bottomTrailing phases, not both"
            )
        }

        if hasAsymmetricEffects {
            let topLeading = try topLeadingArg.map {
                try Self.parsePhaseEffect($0.expression, argument: "topLeading")
            } ?? .identity
            let bottomTrailing = try bottomTrailingArg.map {
                try Self.parsePhaseEffect($0.expression, argument: "bottomTrailing")
            } ?? .identity

            self = .customScrollTransition(
                configuration: configuration,
                axis: axis,
                effect: .asymmetric(topLeading: topLeading, bottomTrailing: bottomTrailing)
            )
            return
        }

        if hasFlatEffects {
            let effectValues = try Self.parseEffectValues(from: syntax)
            self = .customScrollTransition(
                configuration: configuration,
                axis: axis,
                effect: .symmetric(effectValues)
            )
            return
        }

        self = .scrollTransition(configuration: configuration, axis: axis)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .scrollTransition(let configuration, let axis):
            ScrollTransitionBody(
                configuration: configuration,
                axis: axis,
                effect: nil,
                content: _content
            )
        case .customScrollTransition(let configuration, let axis, let effect):
            ScrollTransitionBody(
                configuration: configuration,
                axis: axis,
                effect: effect,
                content: _content
            )
        }
    }

    // MARK: - Parsing Helpers

    private static func parsePhaseEffect(_ expr: ModifierExpr, argument: String) throws -> EffectValues {
        guard case .call(let call) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollTransitionModifier",
                argument: argument,
                reason: "expected phase(...) call, found '\(expr.boundedDescription())'"
            )
        }

        let isPhaseCall = call.callee.identifierName == "phase"
            || call.callee.memberName(allowingBase: "ScrollTransitionEffect") == "phase"
            || call.isInitializerCall(for: ["Phase", "Effect", "ScrollTransitionEffect"], allowImplicitInit: false)
        guard isPhaseCall else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollTransitionModifier",
                argument: argument,
                reason: "expected phase(...) call, found '\(call.boundedDescription())'"
            )
        }

        try call.validateArguments(
            allowedLabels: flatEffectLabels,
            maxUnlabeled: 0,
            modifier: "ScrollTransitionModifier"
        )

        return try parseEffectValues(from: call)
    }

    private static func parseEffectValues(from call: ModifierCall) throws -> EffectValues {
        let opacity = try parseOptionalClampedOpacity(call.argument(named: "opacity"), argument: "opacity") ?? 1.0
        let uniformScale = try parseOptionalPositiveCGFloat(call.argument(named: "scale"), argument: "scale")
        let explicitScaleX = try parseOptionalPositiveCGFloat(call.argument(named: "scaleX"), argument: "scaleX")
        let explicitScaleY = try parseOptionalPositiveCGFloat(call.argument(named: "scaleY"), argument: "scaleY")
        let offsetX = try parseOptionalFiniteCGFloat(call.argument(named: "offsetX"), argument: "offsetX") ?? 0.0
        let offsetY = try parseOptionalFiniteCGFloat(call.argument(named: "offsetY"), argument: "offsetY") ?? 0.0
        let rotation = try parseOptionalDegrees(call.argument(named: "rotation"), argument: "rotation") ?? 0.0
        let blur = try parseOptionalNonNegativeCGFloat(call.argument(named: "blur"), argument: "blur") ?? 0.0
        let hueRotation = try parseOptionalDegrees(call.argument(named: "hueRotation"), argument: "hueRotation") ?? 0.0

        return EffectValues(
            opacity: opacity,
            scaleX: explicitScaleX ?? uniformScale ?? 1.0,
            scaleY: explicitScaleY ?? uniformScale ?? 1.0,
            offsetX: offsetX,
            offsetY: offsetY,
            rotation: rotation,
            blur: blur,
            hueRotation: hueRotation
        )
    }

    private static func parseOptionalFiniteCGFloat(_ arg: ModifierArgument?, argument: String) throws -> CGFloat? {
        guard let arg else { return nil }
        guard let value = CGFloat(finiteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollTransitionModifier",
                argument: argument,
                reason: "expected finite numeric value"
            )
        }
        return value
    }

    private static func parseOptionalPositiveCGFloat(_ arg: ModifierArgument?, argument: String) throws -> CGFloat? {
        guard let arg else { return nil }
        guard let value = CGFloat(positiveFiniteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollTransitionModifier",
                argument: argument,
                reason: "expected strictly positive finite scale value"
            )
        }
        return value
    }

    private static func parseOptionalNonNegativeCGFloat(_ arg: ModifierArgument?, argument: String) throws -> CGFloat? {
        guard let arg else { return nil }
        guard let value = CGFloat(nonNegativeFiniteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollTransitionModifier",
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
                modifier: "ScrollTransitionModifier",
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
            modifier: "ScrollTransitionModifier",
            argument: argument,
            reason: "expected finite angle in degrees or Angle expression"
        )
    }

    // MARK: - Phase Resolution

    internal static func resolvedValues(
        for phase: ScrollTransitionPhase,
        effect: TransitionEffect?,
        reduceMotion: Bool
    ) -> EffectValues {
        guard let effect else {
            // Preserve the default built-in scrollTransition() visual effect.
            if reduceMotion {
                return EffectValues(opacity: phase.isIdentity ? 1.0 : 0.35)
            }
            return EffectValues(
                opacity: phase.isIdentity ? 1.0 : 0.0,
                scaleX: phase.isIdentity ? 1.0 : 0.75,
                scaleY: phase.isIdentity ? 1.0 : 0.75,
                blur: phase.isIdentity ? 0.0 : 10.0
            )
        }

        switch effect {
        case .symmetric(let values):
            let amount = abs(phase.value)
            let signed = phase.value

            if reduceMotion {
                let targetOpacity = values.opacity < 1.0 ? max(0.35, values.opacity) : 0.72
                let opacity = 1.0 + (targetOpacity - 1.0) * amount
                return EffectValues(
                    opacity: opacity,
                    hueRotation: values.hueRotation * signed
                )
            }

            return EffectValues(
                opacity: 1.0 + (values.opacity - 1.0) * amount,
                scaleX: 1.0 + (values.scaleX - 1.0) * CGFloat(amount),
                scaleY: 1.0 + (values.scaleY - 1.0) * CGFloat(amount),
                offsetX: values.offsetX * CGFloat(signed),
                offsetY: values.offsetY * CGFloat(signed),
                rotation: values.rotation * signed,
                blur: values.blur * CGFloat(amount),
                hueRotation: values.hueRotation * signed
            )

        case .asymmetric(let topLeading, let bottomTrailing):
            let target: EffectValues = switch phase {
            case .identity:
                .identity
            case .topLeading:
                topLeading
            case .bottomTrailing:
                bottomTrailing
            }

            if reduceMotion {
                if phase.isIdentity {
                    return .identity
                }
                let targetOpacity = target.opacity < 1.0 ? max(0.35, target.opacity) : 0.72
                return EffectValues(
                    opacity: targetOpacity,
                    hueRotation: target.hueRotation
                )
            }

            return target
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct ScrollTransitionBody: View {
    let configuration: ScrollTransitionConfiguration
    let axis: Axis?
    let effect: ScrollTransitionModifier.TransitionEffect?
    let content: ScrollTransitionModifier.Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reduced = reduceMotion
        let transitionEffect = effect

        content.scrollTransition(configuration, axis: axis) { view, phase in
            let resolved = ScrollTransitionModifier.resolvedValues(
                for: phase,
                effect: transitionEffect,
                reduceMotion: reduced
            )
            return view
                .opacity(resolved.opacity)
                .scaleEffect(x: resolved.scaleX, y: resolved.scaleY)
                .rotationEffect(.degrees(resolved.rotation))
                .offset(x: resolved.offsetX, y: resolved.offsetY)
                .blur(radius: resolved.blur)
                .hueRotation(.degrees(resolved.hueRotation))
        }
    }
}

// MARK: - ScrollTransitionConfiguration SyntaxConvertible

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ScrollTransitionConfiguration: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let name = syntax.memberName(allowingBase: "ScrollTransitionConfiguration") {
            switch name {
            case "interactive":
                self = .interactive
            case "animated":
                self = .animated
            case "identity":
                self = .identity
            default:
                return nil
            }
            return
        }

        if case .call(let call) = syntax,
           call.callee.memberName(allowingBase: "ScrollTransitionConfiguration") == "animated" {
            if call.arguments.isEmpty {
                self = .animated
                return
            }
            if call.arguments.count == 1,
               let animArg = call.unlabeledArgument(at: 0),
               let animation = Animation(syntax: animArg.expression) {
                self = .animated(animation)
                return
            }
        }

        return nil
    }
}
