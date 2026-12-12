import SwiftUI

extension Color: SyntaxConvertible {
    private enum ColorTransform {
        case opacity(Double)
        case mix(with: Color, by: Double, in: Gradient.ColorSpace)
    }

    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained `.opacity(Double)` and `.mix(with:by:in:)` calls
        // (e.g., `Color.red.opacity(0.5)`, `.blue.mix(with: .red, by: 0.5)`).
        var transforms: [ColorTransform] = []
        var current: ModifierExpr = syntax

        peelLoop: while case .call(let call) = current,
                        case .member(let base?, let methodName) = call.callee {
            switch methodName {
            case "opacity":
                guard call.arguments.count == 1,
                      let firstArg = call.unlabeledArgument(at: 0),
                      let opacity = Double(finiteSyntax: firstArg.expression) else {
                    return nil
                }
                transforms.append(.opacity(opacity))
                current = base
            case "mix":
                guard let mixTransform = Self.parseMixTransform(call) else {
                    return nil
                }
                transforms.append(mixTransform)
                current = base
            default:
                break peelLoop
            }
        }

        guard var color = Self.parseBaseColor(current) else {
            return nil
        }

        for transform in transforms.reversed() {
            switch transform {
            case .opacity(let opacity):
                color = color.opacity(opacity)
            case .mix(let other, let fraction, let colorSpace):
                color = color.mix(with: other, by: fraction, in: colorSpace)
            }
        }

        self = color
    }

    private static func parseMixTransform(_ call: ModifierCall) -> ColorTransform? {
        var withColor: Color?
        var fraction: Double?
        var colorSpace: Gradient.ColorSpace?

        for arg in call.arguments {
            guard let label = arg.label else { return nil }
            switch label {
            case "with":
                guard withColor == nil, let parsed = Color(syntax: arg.expression) else { return nil }
                withColor = parsed
            case "by":
                guard fraction == nil, let parsed = Double(finiteSyntax: arg.expression) else { return nil }
                fraction = parsed
            case "in":
                guard colorSpace == nil,
                      let spaceName = arg.expression.memberName(allowingBases: ["Gradient.ColorSpace", "ColorSpace"]) else {
                    return nil
                }
                switch spaceName {
                case "perceptual":
                    colorSpace = .perceptual
                case "device":
                    colorSpace = .device
                default:
                    return nil
                }
            default:
                return nil
            }
        }

        guard let withColor, let fraction else { return nil }
        return .mix(with: withColor, by: fraction, in: colorSpace ?? .perceptual)
    }

    private static func parseBaseColor(_ syntax: ModifierExpr) -> Color? {
        // Handle CSS hex color literals (#RGB, #RGBA, #RRGGBB, #RRGGBBAA)
        if case .cssColor(let hex) = syntax {
            return Color(fromNamedOrCSSHex: hex)
        }

        // Handle CSS functional color calls (rgb(...), rgba(...), hsl(...), hsla(...))
        if case .call(let functionCall) = syntax,
           case .identifier(let functionName) = functionCall.callee {
            switch functionName.lowercased() {
            case "rgb", "rgba":
                return parseCSSRGBCall(functionCall)
            case "hsl", "hsla":
                return parseCSSHSLCall(functionCall)
            default:
                break
            }
        }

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

    // MARK: - CSS Color Function Parsing

    private static func parseCSSRGBCall(_ call: ModifierCall) -> Color? {
        let args = call.arguments
        guard args.count == 3 || args.count == 4,
              args.allSatisfy({ $0.label == nil }) else {
            return nil
        }
        guard let r = parseCSSRGBChannel(args[0].expression),
              let g = parseCSSRGBChannel(args[1].expression),
              let b = parseCSSRGBChannel(args[2].expression) else {
            return nil
        }
        let a: Double
        if args.count == 4 {
            guard let parsedAlpha = parseCSSAlpha(args[3].expression) else { return nil }
            a = parsedAlpha
        } else {
            a = 1.0
        }
        return Color(red: r, green: g, blue: b, opacity: a)
    }

    private static func parseCSSHSLCall(_ call: ModifierCall) -> Color? {
        let args = call.arguments
        guard args.count == 3 || args.count == 4,
              args.allSatisfy({ $0.label == nil }) else {
            return nil
        }
        guard let hueDegrees = parseCSSHueDegrees(args[0].expression),
              let saturation = parseCSSHSLComponent(args[1].expression),
              let lightness = parseCSSHSLComponent(args[2].expression) else {
            return nil
        }
        let alpha: Double
        if args.count == 4 {
            guard let parsedAlpha = parseCSSAlpha(args[3].expression) else { return nil }
            alpha = parsedAlpha
        } else {
            alpha = 1.0
        }

        let rgba = FyreCSSColor.hslToRGBA(
            hueDegrees: hueDegrees,
            saturation: saturation,
            lightness: lightness,
            alpha: alpha
        )
        return Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }

    private static func parsePercentageValue(_ expr: ModifierExpr) -> Double? {
        switch expr {
        case .postfix(let operand, "%"):
            return Double(finiteSyntax: operand)
        case .prefix(let op, .postfix(let operand, "%")) where op == "-" || op == "+":
            guard let value = Double(finiteSyntax: operand) else { return nil }
            return op == "-" ? -value : value
        default:
            return nil
        }
    }

    private static func parseCSSRGBChannel(_ expr: ModifierExpr) -> Double? {
        if let pct = parsePercentageValue(expr) {
            return min(max(pct / 100.0, 0.0), 1.0)
        }
        guard let num = Double(finiteSyntax: expr) else { return nil }
        return min(max(num / 255.0, 0.0), 1.0)
    }

    private static func parseCSSAlpha(_ expr: ModifierExpr) -> Double? {
        if let pct = parsePercentageValue(expr) {
            return min(max(pct / 100.0, 0.0), 1.0)
        }
        guard let num = Double(finiteSyntax: expr) else { return nil }
        return min(max(num, 0.0), 1.0)
    }

    private static func parseCSSHueDegrees(_ expr: ModifierExpr) -> Double? {
        if case .angleDegrees(let deg, _) = expr, deg.isFinite {
            return deg
        }
        if case .prefix(let op, .angleDegrees(let deg, _)) = expr,
           (op == "-" || op == "+"),
           deg.isFinite {
            return op == "-" ? -deg : deg
        }
        return Double(finiteSyntax: expr)
    }

    private static func parseCSSHSLComponent(_ expr: ModifierExpr) -> Double? {
        if let pct = parsePercentageValue(expr) {
            return min(max(pct / 100.0, 0.0), 1.0)
        }
        guard let num = Double(finiteSyntax: expr) else { return nil }
        if num > 1.0 {
            return min(max(num / 100.0, 0.0), 1.0)
        }
        return min(max(num, 0.0), 1.0)
    }
}
