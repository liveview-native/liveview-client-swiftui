import SwiftUI

extension StrokeStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .call(let functionCall) = syntax else {
            return nil
        }

        let isValidCall: Bool
        switch functionCall.callee {
        case .identifier("StrokeStyle"):
            isValidCall = true
        case .member(let base, "init"):
            isValidCall = base == nil || base?.identifierName == "StrokeStyle"
        default:
            isValidCall = false
        }

        guard isValidCall else { return nil }

        // Parse StrokeStyle(lineWidth:lineCap:lineJoin:miterLimit:dash:dashPhase:)
        var lineWidth: CGFloat = 1
        var lineCap: CGLineCap = .butt
        var lineJoin: CGLineJoin = .miter
        var miterLimit: CGFloat = 10
        var dash: [CGFloat] = []
        var dashPhase: CGFloat = 0

        for arg in functionCall.arguments {
            switch arg.label {
            case "lineWidth":
                guard let v = CGFloat(syntax: arg.expression), v.isFinite, v >= 0 else { return nil }
                lineWidth = v
            case "lineCap":
                guard let v = CGLineCap(syntax: arg.expression) else { return nil }
                lineCap = v
            case "lineJoin":
                guard let v = CGLineJoin(syntax: arg.expression) else { return nil }
                lineJoin = v
            case "miterLimit":
                guard let v = CGFloat(syntax: arg.expression), v.isFinite, v >= 0 else { return nil }
                miterLimit = v
            case "dashPhase":
                guard let v = CGFloat(syntax: arg.expression), v.isFinite else { return nil }
                dashPhase = v
            case "dash":
                guard case .array(let elements) = arg.expression else { return nil }
                var parsedDash: [CGFloat] = []
                for element in elements {
                    guard let value = CGFloat(syntax: element),
                          value.isFinite,
                          value >= 0 else {
                        return nil
                    }
                    parsedDash.append(value)
                }
                // CoreGraphics rejects / stalls on non-empty all-zero dash patterns (e.g. [0, 0])
                if !parsedDash.isEmpty && parsedDash.allSatisfy({ $0 == 0 }) {
                    return nil
                }
                dash = parsedDash
            default:
                return nil
            }
        }

        self.init(
            lineWidth: lineWidth,
            lineCap: lineCap,
            lineJoin: lineJoin,
            miterLimit: miterLimit,
            dash: dash,
            dashPhase: dashPhase
        )
    }
}

extension CGLineCap: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if case .member(let base, let name) = syntax,
           base == nil || base?.identifierName == "CGLineCap" {
            switch name {
            case "butt":
                self = .butt
            case "round":
                self = .round
            case "square":
                self = .square
            default:
                return nil
            }
        } else {
            return nil
        }
    }
}

extension CGLineJoin: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if case .member(let base, let name) = syntax,
           base == nil || base?.identifierName == "CGLineJoin" {
            switch name {
            case "miter":
                self = .miter
            case "round":
                self = .round
            case "bevel":
                self = .bevel
            default:
                return nil
            }
        } else {
            return nil
        }
    }
}
