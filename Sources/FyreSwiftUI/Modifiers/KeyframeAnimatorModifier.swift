import SwiftUI
import FyreBridge

/// Declarative multi-track keyframe animation backed by SwiftUI's `KeyframeAnimator`.
///
/// Independently animates X/Y translation, squash-and-stretch X/Y scale, 2D rotation,
/// 3D Y-axis rotation, and opacity using `SpringKeyframe`, `CubicKeyframe`, and `LinearKeyframe`.
///
/// ## Examples
/// * `keyframeAnimator(.jellyBounce, trigger: bounceTick)`
/// * `keyframeAnimator(.shakeError, trigger: shakeTick)`
/// * `keyframeAnimator(.cardFlip3D, trigger: flipTick)`
/// * `keyframeAnimator(.elasticPop, trigger: popTick)`
/// * `keyframeAnimator(.rocketLaunch, trigger: launchTick)`
/// * `keyframeAnimator(.jellyBounce, repeating: true)`
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum KeyframeAnimatorModifier: @unchecked Sendable {
    public enum Preset: String, Sendable, Equatable, CaseIterable {
        case jellyBounce
        case shakeError
        case cardFlip3D
        case elasticPop
        case rocketLaunch
    }

    case triggered(Preset, triggerAttribute: String)
    case repeating(Preset, isRepeating: Bool)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension KeyframeAnimatorModifier: RuntimeViewModifier {
    public static var baseName: String { "keyframeAnimator" }

    public init(syntax: ModifierCall) throws {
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
                reason: "expected .jellyBounce, .shakeError, .cardFlip3D, .elasticPop, or .rocketLaunch"
            )
        }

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
                self = .triggered(preset, triggerAttribute: binding.attributeName)
            } else if let ident = triggerArg.expression.identifierName {
                self = .triggered(preset, triggerAttribute: ident)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "KeyframeAnimatorModifier",
                    argument: "trigger",
                    reason: "expected an attribute identifier or $binding"
                )
            }
            return
        }

        if let repeatingArg {
            guard let isRepeating = Bool(syntax: repeatingArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "KeyframeAnimatorModifier",
                    argument: "repeating",
                    reason: "expected Bool literal"
                )
            }
            self = .repeating(preset, isRepeating: isRepeating)
            return
        }

        self = .repeating(preset, isRepeating: true)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .triggered(let preset, let triggerAttribute):
            KeyframeTriggeredBody(preset: preset, triggerAttribute: triggerAttribute, content: _content)
        case .repeating(let preset, let isRepeating):
            KeyframeRepeatingBody(preset: preset, isRepeating: isRepeating, content: _content)
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct FyreKeyframeValues: Sendable {
    var offsetX: CGFloat = 0
    var offsetY: CGFloat = 0
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1
    var rotationDegrees: Double = 0
    var rotation3DYDegrees: Double = 0
    var opacity: Double = 1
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
