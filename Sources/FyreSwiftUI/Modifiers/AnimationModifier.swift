import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for applying animations to views.
/// Supports:
/// - `.animation(.easeInOut)` - animates whenever the enclosing `FyreNode`'s style/attributes/text change
/// - `.animation(.spring, value: identifier)` - animates when the attribute named `identifier` changes
/// - `.animation(.spring, value: <literal>)` - animates with a literal Equatable value
public enum AnimationModifier: @unchecked Sendable {
    case animation(Animation?)
    case animationWithValue(Animation?, attributeName: String)
    case animationWithLiteralValue(Animation?, literalValue: String)
}

extension AnimationModifier: RuntimeViewModifier {
    public static var baseName: String { "animation" }

    private static func parseLiteralValueToken(_ expr: ExprSyntax) -> String? {
        if expr.is(NilLiteralExprSyntax.self) {
            return "nil"
        }
        if let boolVal = Bool(syntax: expr) {
            return "bool:\(boolVal)"
        }
        if let intVal = Int(syntax: expr) {
            return "int:\(intVal)"
        }
        if let doubleVal = Double(syntax: expr), doubleVal.isFinite {
            return "double:\(doubleVal)"
        }
        if let stringVal = String(syntax: expr) {
            return "string:\(stringVal)"
        }
        return nil
    }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        // Try to parse .animation(anim, value: identifierOrLiteral)
        if let valueArg = syntax.argument(named: "value") {
            do {
                try syntax.validateArguments(allowedLabels: ["value"], maxUnlabeled: 1, modifier: "AnimationModifier")
                guard let firstArg = syntax.unlabeledArgument(at: 0) else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "AnimationModifier", argument: "animation")
                }

                let animation: Animation?
                if firstArg.expression.is(NilLiteralExprSyntax.self) {
                    animation = nil
                } else if let parsed = Animation(syntax: firstArg.expression) {
                    animation = parsed
                } else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "AnimationModifier",
                        argument: "animation",
                        reason: "could not parse '\(firstArg.expression.trimmedDescription)' as Animation"
                    )
                }

                if let declRef = valueArg.expression.as(DeclReferenceExprSyntax.self) {
                    let rawName = declRef.baseName.text
                    let attributeName = rawName.hasPrefix("$") && rawName.count > 1
                        ? String(rawName.dropFirst())
                        : rawName
                    self = .animationWithValue(animation, attributeName: attributeName)
                    return
                }

                if let literalToken = Self.parseLiteralValueToken(valueArg.expression) {
                    self = .animationWithLiteralValue(animation, literalValue: literalToken)
                    return
                }

                throw ModifierParseError.invalidArgumentValue(
                    modifier: "AnimationModifier",
                    argument: "value",
                    reason: "value must be an attribute identifier or literal"
                )
            } catch {
                errors.append(error)
                throw ModifierParseError.noMatchingVariant(modifier: "AnimationModifier", errors: errors)
            }
        }

        // Parse .animation() or .animation(.easeInOut) or .animation(nil)
        do {
            try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "AnimationModifier")

            if syntax.arguments.isEmpty {
                self = .animation(.default)
                return
            }

            let animation: Animation? = try syntax.parseOptionalUnlabeledArgument(
                at: 0,
                name: "animation",
                modifier: "AnimationModifier"
            )
            self = .animation(animation)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "AnimationModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .animation(let animation):
            AnimationNodeChangeBody(animation: animation, content: _content)
        case .animationWithValue(let animation, let attributeName):
            AnimationModifierBody(animation: animation, attributeName: attributeName, content: _content)
        case .animationWithLiteralValue(let animation, let literalValue):
            _content.animation(animation, value: literalValue)
        }
    }
}

/// Equatable snapshot token of a node's style, attributes, and text for 1-arg `.animation(_:)`.
private struct NodeAnimationToken: Equatable {
    let attributes: [String: String]
    let textValue: String
}

/// Helper view for 1-arg `.animation(_:)` that observes changes to the enclosing `FyreNode`.
private struct AnimationNodeChangeBody<Content: View>: View {
    let animation: Animation?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?

    var body: some View {
        if let node {
            let token = NodeAnimationToken(attributes: node.attributes, textValue: node.textValue)
            content.animation(animation, value: token)
        } else {
            content
        }
    }
}

/// Helper view that reads the attribute value from the node environment.
private struct AnimationModifierBody<Content: View>: View {
    let animation: Animation?
    let attributeName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?

    var body: some View {
        if let node {
            let value = node.attributes[attributeName] ?? ""
            content.animation(animation, value: value)
        } else {
            content
        }
    }
}
