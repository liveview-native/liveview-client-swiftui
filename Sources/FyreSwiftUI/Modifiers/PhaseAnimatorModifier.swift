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
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum PhaseAnimatorModifier: @unchecked Sendable {
    public enum Preset: String, Sendable, Equatable, CaseIterable {
        case pulse
        case float
        case heartbeat
        case orbit
        case breatheGlow
        case tilt3D
    }

    case continuous(Preset)
    case triggered(Preset, triggerAttribute: String)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension PhaseAnimatorModifier: RuntimeViewModifier {
    public static var baseName: String { "phaseAnimator" }

    public init(syntax: ModifierCall) throws {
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
                reason: "expected .pulse, .float, .heartbeat, .orbit, .breatheGlow, or .tilt3D"
            )
        }

        if let triggerArg = syntax.argument(named: "trigger") {
            if let binding = NodeBinding<String>(syntax: triggerArg.expression) {
                self = .triggered(preset, triggerAttribute: binding.attributeName)
            } else if let ident = triggerArg.expression.identifierName {
                self = .triggered(preset, triggerAttribute: ident)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "PhaseAnimatorModifier",
                    argument: "trigger",
                    reason: "expected an attribute identifier or $binding"
                )
            }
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
