import SwiftUI

extension AnyTransition: SyntaxConvertible {
    private static let maxNestingDepth = 16

    public init?(syntax: ModifierExpr) {
        guard let parsed = Self.parse(syntax, depth: 0) else { return nil }
        self = parsed
    }

    private static func parseEdge(_ expr: ModifierExpr) -> Edge? {
        guard let name = expr.memberName(allowingBase: "Edge") else { return nil }
        switch name {
        case "top": return .top
        case "leading": return .leading
        case "bottom": return .bottom
        case "trailing": return .trailing
        default: return nil
        }
    }

    private static func parse(_ syntax: ModifierExpr, depth: Int) -> AnyTransition? {
        guard depth < Self.maxNestingDepth else { return nil }

        // Handle chained `.combined(with:)` calls, e.g. `.move(edge: .bottom).combined(with: .opacity)`
        if case .call(let call) = syntax,
           case .member(let base?, "combined") = call.callee,
           base.identifierName != "AnyTransition" {
            guard call.arguments.count == 1,
                  let withArg = call.argument(named: "with"),
                  let lhs = Self.parse(base, depth: depth + 1),
                  let rhs = Self.parse(withArg.expression, depth: depth + 1) else {
                return nil
            }
            return lhs.combined(with: rhs)
        }

        // Handle simple member access like `.opacity`, `.slide`, `.scale`
        if let name = syntax.memberName(allowingBase: "AnyTransition") {
            switch name {
            case "identity": return .identity
            case "opacity": return .opacity
            case "slide": return .slide
            case "scale": return .scale
            default: return nil
            }
        }

        // Handle parameterized transitions: `.move(edge:)`, `.push(from:)`, `.scale(scale:anchor:)`,
        // `.offset(x:y:)`, `.asymmetric(insertion:removal:)`
        if case .call(let call) = syntax,
           let name = call.callee.memberName(allowingBase: "AnyTransition") {
            switch name {
            case "move":
                guard call.arguments.count == 1,
                      let edgeArg = call.argument(named: "edge"),
                      let edge = Self.parseEdge(edgeArg.expression) else {
                    return nil
                }
                return .move(edge: edge)

            case "push":
                guard call.arguments.count == 1,
                      let fromArg = call.argument(named: "from"),
                      let edge = Self.parseEdge(fromArg.expression) else {
                    return nil
                }
                return .push(from: edge)

            case "scale":
                var scaleValue: CGFloat = 0
                var anchorValue: UnitPoint = .center
                for arg in call.arguments {
                    switch arg.label {
                    case "scale":
                        guard let parsed = CGFloat(nonNegativeFiniteSyntax: arg.expression) else { return nil }
                        scaleValue = parsed
                    case "anchor":
                        guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
                        anchorValue = parsed
                    default:
                        return nil
                    }
                }
                return .scale(scale: scaleValue, anchor: anchorValue)

            case "offset":
                var x: CGFloat = 0
                var y: CGFloat = 0
                for arg in call.arguments {
                    switch arg.label {
                    case "x":
                        guard let parsed = CGFloat(finiteSyntax: arg.expression) else { return nil }
                        x = parsed
                    case "y":
                        guard let parsed = CGFloat(finiteSyntax: arg.expression) else { return nil }
                        y = parsed
                    default:
                        return nil
                    }
                }
                return .offset(x: x, y: y)

            case "asymmetric":
                guard call.arguments.count == 2,
                      let insertionArg = call.argument(named: "insertion"),
                      let removalArg = call.argument(named: "removal"),
                      let insertion = Self.parse(insertionArg.expression, depth: depth + 1),
                      let removal = Self.parse(removalArg.expression, depth: depth + 1) else {
                    return nil
                }
                return .asymmetric(insertion: insertion, removal: removal)

            default:
                return nil
            }
        }

        return nil
    }
}
