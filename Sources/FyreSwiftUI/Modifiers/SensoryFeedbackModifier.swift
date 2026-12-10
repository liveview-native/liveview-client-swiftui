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
        var errors: [Error] = []

        // Parse .sensoryFeedback(.success, trigger: attributeName)
        #if os(visionOS)
        if #available(visionOS 26.0, *) {
            do {
                guard let feedbackArg = syntax.arguments.first,
                      let feedback = Self.parseVisionOSFeedback(feedbackArg.expression) else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "feedback")
                }

                guard let triggerArg = syntax.argument(named: "trigger") else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "trigger")
                }

                guard let attributeName = triggerArg.expression.identifierName else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "trigger must be an identifier")
                }

                self = .sensoryFeedback(feedback, attributeName: attributeName)
                return
            } catch {
                errors.append(error)
            }
        }
        #else
        do {
            guard let feedbackArg = syntax.arguments.first,
                  let feedback = SensoryFeedback(syntax: feedbackArg.expression) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "feedback")
            }

            guard let triggerArg = syntax.argument(named: "trigger") else {
                throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "trigger")
            }

            // The trigger should be an identifier (attribute name)
            guard let attributeName = triggerArg.expression.identifierName else {
                throw ModifierParseError.missingRequiredArgument(modifier: "SensoryFeedbackModifier", argument: "trigger must be an identifier")
            }

            self = .sensoryFeedback(feedback, attributeName: attributeName)
            return
        } catch {
            errors.append(error)
        }
        #endif

        throw ModifierParseError.noMatchingVariant(modifier: "SensoryFeedbackModifier", errors: errors)
    }

    #if os(visionOS)
    @available(visionOS 26.0, *)
    private static func parseVisionOSFeedback(_ syntax: ModifierExpr) -> SensoryFeedback? {
        if case .member(_, let name) = syntax {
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
           case .member(_, "impact") = functionCall.callee {
            if let flexibilityArg = functionCall.argument(named: "flexibility"),
               let flexibilityName = flexibilityArg.expression.memberName {
                let flexibility: SensoryFeedback.Flexibility? = switch flexibilityName {
                case "rigid": .rigid
                case "solid": .solid
                case "soft": .soft
                default: nil
                }
                if let flexibility {
                    let intensity = functionCall.argument(named: "intensity")
                        .flatMap({ Double(syntax: $0.expression) }) ?? 1.0
                    return .impact(flexibility: flexibility, intensity: intensity)
                }
            }
            if let weightArg = functionCall.argument(named: "weight"),
               let weightName = weightArg.expression.memberName {
                let weight: SensoryFeedback.Weight? = switch weightName {
                case "light": .light
                case "medium": .medium
                case "heavy": .heavy
                default: nil
                }
                if let weight {
                    let intensity = functionCall.argument(named: "intensity")
                        .flatMap({ Double(syntax: $0.expression) }) ?? 1.0
                    return .impact(weight: weight, intensity: intensity)
                }
            }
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

    var body: some View {
        if let node {
            // Read the attribute value to use as the feedback trigger
            let value = node.attributes[attributeName] ?? ""
            content.sensoryFeedback(feedback, trigger: value)
        } else {
            content
        }
    }
}
