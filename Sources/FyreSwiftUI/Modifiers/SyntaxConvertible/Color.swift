import SwiftUI

extension Color: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained `.opacity(Double)` calls (e.g., `Color.red.opacity(0.5)`, `.blue.opacity(0.2)`).
        var opacities: [Double] = []
        var current: ModifierExpr = syntax

        while case .call(let call) = current,
              case .member(let base?, "opacity") = call.callee {
            guard call.arguments.count == 1,
                  let firstArg = call.unlabeledArgument(at: 0),
                  let opacity = Double(finiteSyntax: firstArg.expression) else {
                return nil
            }
            opacities.append(opacity)
            current = base
        }

        guard var color = Self.parseBaseColor(current) else {
            return nil
        }

        for opacity in opacities.reversed() {
            color = color.opacity(opacity)
        }

        self = color
    }

    private static func parseBaseColor(_ syntax: ModifierExpr) -> Color? {
        // Handle member access expressions (e.g., Color.red, .blue, SwiftUI.Color.secondary)
        if let name = syntax.memberName(allowingBase: "Color") {
            switch name {
            case "red": return .red
            case "orange": return .orange
            case "yellow": return .yellow
            case "green": return .green
            case "mint": return .mint
            case "teal": return .teal
            case "cyan": return .cyan
            case "blue": return .blue
            case "indigo": return .indigo
            case "purple": return .purple
            case "pink": return .pink
            case "brown": return .brown
            case "white": return .white
            case "gray": return .gray
            case "black": return .black
            case "clear": return .clear
            case "primary": return .primary
            case "secondary": return .secondary
            case "accentColor": return .accentColor
            default: return nil
            }
        }

        // Handle function call expressions (e.g., Color(red:green:blue:), Color.init(...))
        if case .call(let functionCall) = syntax,
           functionCall.isInitializerCall(for: "Color") {
            let args = functionCall.arguments

            // Color(_ name: String)
            if args.count == 1,
               let firstArg = functionCall.unlabeledArgument(at: 0),
               let nameValue = String(syntax: firstArg.expression) {
                return Color(nameValue)
            }

            // Parse RGB, HSB, and grayscale components with finite validation
            var red: Double?
            var green: Double?
            var blue: Double?
            var opacity: Double?
            var colorSpace: Color.RGBColorSpace?

            var hue: Double?
            var saturation: Double?
            var brightness: Double?

            var white: Double?

            for (index, arg) in args.enumerated() {
                let label = arg.label

                // Allow unlabeled color space as first arg: Color(.sRGB, red: ..., green: ..., blue: ...)
                if label == nil, index == 0,
                   let spaceName = arg.expression.memberName(allowingBases: ["Color.RGBColorSpace", "RGBColorSpace"]) {
                    guard colorSpace == nil else { return nil }
                    switch spaceName {
                    case "sRGB": colorSpace = .sRGB
                    case "sRGBLinear": colorSpace = .sRGBLinear
                    case "displayP3": colorSpace = .displayP3
                    default: return nil
                    }
                    continue
                }

                switch label {
                case "red":
                    guard red == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    red = v
                case "green":
                    guard green == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    green = v
                case "blue":
                    guard blue == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    blue = v
                case "opacity":
                    guard opacity == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    opacity = v
                case "hue":
                    guard hue == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    hue = v
                case "saturation":
                    guard saturation == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    saturation = v
                case "brightness":
                    guard brightness == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    brightness = v
                case "white":
                    guard white == nil, let v = Double(finiteSyntax: arg.expression) else { return nil }
                    white = v
                case "colorSpace":
                    guard colorSpace == nil,
                          let spaceName = arg.expression.memberName(allowingBases: ["Color.RGBColorSpace", "RGBColorSpace"]) else {
                        return nil
                    }
                    switch spaceName {
                    case "sRGB": colorSpace = .sRGB
                    case "sRGBLinear": colorSpace = .sRGBLinear
                    case "displayP3": colorSpace = .displayP3
                    default: return nil
                    }
                default:
                    return nil
                }
            }

            let resolvedOpacity = opacity ?? 1.0
            let resolvedColorSpace = colorSpace ?? .sRGB

            let hasRGB = red != nil || green != nil || blue != nil
            let hasHSB = hue != nil || saturation != nil || brightness != nil
            let hasWhite = white != nil
            let variantCount = (hasRGB ? 1 : 0) + (hasHSB ? 1 : 0) + (hasWhite ? 1 : 0)
            guard variantCount == 1 else { return nil }

            if let r = red, let g = green, let b = blue {
                return Color(resolvedColorSpace, red: r, green: g, blue: b, opacity: resolvedOpacity)
            }

            if let h = hue, let s = saturation, let b = brightness, colorSpace == nil {
                return Color(hue: h, saturation: s, brightness: b, opacity: resolvedOpacity)
            }

            if let w = white {
                return Color(resolvedColorSpace, white: w, opacity: resolvedOpacity)
            }
        }

        return nil
    }
}
