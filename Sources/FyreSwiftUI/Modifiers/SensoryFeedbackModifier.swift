import SwiftUI
import FyreBridge

/// Modifier for playing haptic/audio feedback when a trigger value changes.
///
/// Usage:
/// ```html
/// <!-- Play success feedback when "count" attribute changes -->
/// <button modifiers="sensoryFeedback(.success, trigger: count)">
///     <text template="label">Tap me</text>
/// </button>
///
/// <!-- Play impact feedback with custom weight -->
/// <vstack modifiers="sensoryFeedback(.impact(weight: .heavy), trigger: state)">
/// ```
///
/// The `trigger` parameter should be an identifier that corresponds to an attribute
/// on the element. When that attribute's value changes, the feedback will play.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum SensoryFeedbackModifier: @unchecked Sendable {
    #if os(visionOS)
    case sensoryFeedback(Any, attributeName: String)
    #else
    case sensoryFeedback(SensoryFeedback, attributeName: String)
    #endif
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension SensoryFeedbackModifier: RuntimeViewModifier {
    public static var baseName: String { "sensoryFeedback" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["trigger"],
            maxUnlabeled: 1,
            modifier: "SensoryFeedbackModifier"
        )

        guard let feedbackArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "feedback")
        }

        // Validate finite, non-negative intensity on `.impact(...)` across all platforms.
        try Self.validateFeedbackExpression(feedbackArg.expression)

        guard let triggerArg = syntax.argument(named: "trigger") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "trigger")
        }

        guard let attributeName = triggerArg.expression.identifierName, !attributeName.isEmpty else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SensoryFeedbackModifier",
                argument: "trigger",
                reason: "trigger must be an attribute identifier"
            )
        }

        #if os(visionOS)
        if #available(visionOS 26.0, *) {
            guard let feedback = Self.parseVisionOSFeedback(feedbackArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "SensoryFeedbackModifier",
                    argument: "feedback",
                    reason: "could not parse '\(feedbackArg.expression.boundedDescription())' as SensoryFeedback"
                )
            }
            self = .sensoryFeedback(feedback, attributeName: attributeName)
            return
        }
        throw ModifierParseError.noMatchingVariant(modifier: "SensoryFeedbackModifier", errors: [])
        #else
        guard let feedback = SensoryFeedback(syntax: feedbackArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SensoryFeedbackModifier",
                argument: "feedback",
                reason: "could not parse '\(feedbackArg.expression.boundedDescription())' as SensoryFeedback"
            )
        }
        self = .sensoryFeedback(feedback, attributeName: attributeName)
        #endif
    }

    private static func validateFeedbackExpression(_ syntax: ModifierExpr) throws {
        if case .call(let call) = syntax,
           let calleeName = call.callee.memberName(allowingBase: "SensoryFeedback"),
           calleeName == "impact" {
            if let intensityArg = call.argument(named: "intensity") {
                guard let intensity = Double(nonNegativeFiniteSyntax: intensityArg.expression),
                      intensity <= 1.0 else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "SensoryFeedbackModifier",
                        argument: "intensity",
                        reason: "intensity must be a finite Double in 0...1"
                    )
                }
            }
        }
    }

    #if os(visionOS)
    @available(visionOS 26.0, *)
    private static func parseVisionOSFeedback(_ syntax: ModifierExpr) -> SensoryFeedback? {
        if let name = syntax.memberName(allowingBase: "SensoryFeedback") {
            switch name {
            case "success": return .success
            case "warning": return .warning
            case "error": return .error
            case "selection": return .selection
            case "increase": return .increase
            case "decrease": return .decrease
            case "start": return .start
            case "stop": return .stop
            case "alignment": return .alignment
            case "levelChange": return .levelChange
            case "impact": return .impact
            case "pathComplete": return .pathComplete
            default: return nil
            }
        }

        if case .call(let functionCall) = syntax,
           functionCall.callee.memberName(allowingBase: "SensoryFeedback") == "impact" {
            let hasFlexibility = functionCall.argument(named: "flexibility") != nil
            let hasWeight = functionCall.argument(named: "weight") != nil
            if hasFlexibility && hasWeight {
                return nil
            }

            let intensity: Double
            if let intensityArg = functionCall.argument(named: "intensity") {
                guard let parsed = Double(nonNegativeFiniteSyntax: intensityArg.expression),
                      parsed <= 1.0 else {
                    return nil
                }
                intensity = parsed
            } else {
                intensity = 1.0
            }

            if let flexibilityArg = functionCall.argument(named: "flexibility") {
                guard (try? functionCall.validateArguments(allowedLabels: ["flexibility", "intensity"], maxUnlabeled: 0, modifier: "SensoryFeedback")) != nil,
                      let flexibilityName = flexibilityArg.expression.memberName(allowingBases: ["SensoryFeedback.Flexibility", "Flexibility"]) else {
                    return nil
                }
                let flexibility: SensoryFeedback.Flexibility? = switch flexibilityName {
                case "rigid": .rigid
                case "solid": .solid
                case "soft": .soft
                default: nil
                }
                guard let flexibility else { return nil }
                return .impact(flexibility: flexibility, intensity: intensity)
            }

            if let weightArg = functionCall.argument(named: "weight") {
                guard (try? functionCall.validateArguments(allowedLabels: ["weight", "intensity"], maxUnlabeled: 0, modifier: "SensoryFeedback")) != nil,
                      let weightName = weightArg.expression.memberName(allowingBases: ["SensoryFeedback.Weight", "Weight"]) else {
                    return nil
                }
                let weight: SensoryFeedback.Weight? = switch weightName {
                case "light": .light
                case "medium": .medium
                case "heavy": .heavy
                default: nil
                }
                guard let weight else { return nil }
                return .impact(weight: weight, intensity: intensity)
            }

            guard functionCall.arguments.isEmpty else { return nil }
            return .impact
        }

        return nil
    }
    #endif

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(visionOS)
        switch self {
        case .sensoryFeedback(let feedbackAny, let attributeName):
            if #available(visionOS 26.0, *) {
                if let feedback = feedbackAny as? SensoryFeedback {
                    SensoryFeedbackModifierBody(feedback: feedback, attributeName: attributeName, content: _content)
                } else {
                    _content
                }
            } else {
                _content
            }
        }
        #else
        switch self {
        case .sensoryFeedback(let feedback, let attributeName):
            SensoryFeedbackModifierBody(feedback: feedback, attributeName: attributeName, content: _content)
        }
        #endif
    }
}

/// Helper view that reads the attribute value from the node environment
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 26.0, *)
private struct SensoryFeedbackModifierBody<Content: View>: View {
    let feedback: SensoryFeedback
    let attributeName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        if !frozen, let activeNode {
            // Read the attribute value to use as the feedback trigger
            let value = activeNode.attributes[attributeName] ?? ""
            content.sensoryFeedback(feedback, trigger: value)
        } else {
            content
        }
    }
}
