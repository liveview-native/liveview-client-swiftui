import SwiftUI
import SwiftSyntax

extension Color: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle member access expressions (e.g., Color.red, .blue)
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self) {
            let isValidBase: Bool
            if memberAccess.base == nil {
                isValidBase = true
            } else if let base = memberAccess.base?.as(DeclReferenceExprSyntax.self),
                      base.baseName.text == "Color" {
                isValidBase = true
            } else {
                isValidBase = false
            }

            guard isValidBase else { return nil }

            switch memberAccess.declName.baseName.text {
            case "red": self = .red
            case "orange": self = .orange
            case "yellow": self = .yellow
            case "green": self = .green
            case "mint": self = .mint
            case "teal": self = .teal
            case "cyan": self = .cyan
            case "blue": self = .blue
            case "indigo": self = .indigo
            case "purple": self = .purple
            case "pink": self = .pink
            case "brown": self = .brown
            case "white": self = .white
            case "gray": self = .gray
            case "black": self = .black
            case "clear": self = .clear
            case "primary": self = .primary
            case "secondary": self = .secondary
            case "accentColor": self = .accentColor
            default: return nil
            }
            return
        }

        // Handle function call expressions (e.g., Color(red:green:blue:))
        if let functionCall = syntax.as(FunctionCallExprSyntax.self) {
            guard let calledExpr = functionCall.calledExpression.as(DeclReferenceExprSyntax.self),
                  calledExpr.baseName.text == "Color"
            else { return nil }

            let args = functionCall.arguments

            // Color(_ name: String)
            if args.count == 1,
               let firstArg = functionCall.unlabeledArgument(at: 0),
               let nameValue = String(syntax: firstArg.expression) {
                self = Color(nameValue)
                return
            }

            // Parse RGB, HSB, and grayscale components with finite validation
            var red: Double?
            var green: Double?
            var blue: Double?
            var opacity: Double = 1.0
            var colorSpace: Color.RGBColorSpace = .sRGB

            var hue: Double?
            var saturation: Double?
            var brightness: Double?

            var white: Double?

            for (index, arg) in args.enumerated() {
                let label = arg.label?.text

                // Allow unlabeled color space as first arg: Color(.sRGB, red: ..., green: ..., blue: ...)
                if label == nil, index == 0,
                   let memberAccess = arg.expression.as(MemberAccessExprSyntax.self),
                   memberAccess.base == nil {
                    switch memberAccess.declName.baseName.text {
                    case "sRGB": colorSpace = .sRGB
                    case "sRGBLinear": colorSpace = .sRGBLinear
                    case "displayP3": colorSpace = .displayP3
                    default: return nil
                    }
                    continue
                }

                switch label {
                case "red":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    red = v
                case "green":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    green = v
                case "blue":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    blue = v
                case "opacity":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    opacity = v
                case "hue":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    hue = v
                case "saturation":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    saturation = v
                case "brightness":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    brightness = v
                case "white":
                    guard let v = Double(syntax: arg.expression), v.isFinite else { return nil }
                    white = v
                case "colorSpace":
                    guard let memberAccess = arg.expression.as(MemberAccessExprSyntax.self),
                          memberAccess.base == nil else {
                        return nil
                    }
                    switch memberAccess.declName.baseName.text {
                    case "sRGB": colorSpace = .sRGB
                    case "sRGBLinear": colorSpace = .sRGBLinear
                    case "displayP3": colorSpace = .displayP3
                    default: return nil
                    }
                default:
                    return nil
                }
            }

            if let r = red, let g = green, let b = blue {
                self = Color(colorSpace, red: r, green: g, blue: b, opacity: opacity)
                return
            }

            if let h = hue, let s = saturation, let b = brightness {
                self = Color(hue: h, saturation: s, brightness: b, opacity: opacity)
                return
            }

            if let w = white {
                self = Color(colorSpace, white: w, opacity: opacity)
                return
            }
        }

        return nil
    }
}
