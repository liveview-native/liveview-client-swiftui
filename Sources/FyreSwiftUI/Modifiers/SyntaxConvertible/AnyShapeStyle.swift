import SwiftUI
import SwiftSyntax

extension AnyShapeStyle: SyntaxConvertible {
    private enum StyleTransform {
        case secondary
        case tertiary
        case quaternary
        case quinary
        case opacity(Double)
        case blendMode(BlendMode)
        case shadow(ShadowStyle)
    }

    public init?(syntax: some SyntaxProtocol) {
        // Iteratively peel chained style transforms (e.g., .blue.opacity(0.5).tertiary)
        // from outermost to innermost so deep chains never recurse on the call stack.
        var transforms: [StyleTransform] = []
        var current: Syntax = Syntax(syntax)

        while true {
            if let memberAccess = current.as(MemberAccessExprSyntax.self),
               let base = memberAccess.base {
                let name = memberAccess.declName.baseName.text
                switch name {
                case "secondary":
                    transforms.append(.secondary)
                    current = Syntax(base)
                    continue
                case "tertiary":
                    transforms.append(.tertiary)
                    current = Syntax(base)
                    continue
                case "quaternary":
                    transforms.append(.quaternary)
                    current = Syntax(base)
                    continue
                case "quinary":
                    transforms.append(.quinary)
                    current = Syntax(base)
                    continue
                default:
                    // Could be Color.red or similar qualified base — stop peeling.
                    break
                }
            } else if let functionCall = current.as(FunctionCallExprSyntax.self),
                      let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self),
                      let base = memberAccess.base {
                let methodName = memberAccess.declName.baseName.text
                switch methodName {
                case "opacity":
                    guard functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let opacity = Double(syntax: firstArg.expression),
                          opacity.isFinite else {
                        return nil
                    }
                    transforms.append(.opacity(opacity))
                    current = Syntax(base)
                    continue
                case "blendMode":
                    guard functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let blendMode = BlendMode(syntax: firstArg.expression) else {
                        return nil
                    }
                    transforms.append(.blendMode(blendMode))
                    current = Syntax(base)
                    continue
                case "shadow":
                    guard functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let shadowStyle = ShadowStyle(syntax: firstArg.expression) else {
                        return nil
                    }
                    transforms.append(.shadow(shadowStyle))
                    current = Syntax(base)
                    continue
                default:
                    break
                }
            }
            break
        }

        guard var style = Self.parseBaseStyle(current) else {
            return nil
        }

        for transform in transforms.reversed() {
            switch transform {
            case .secondary:
                style = AnyShapeStyle(style.secondary)
            case .tertiary:
                style = AnyShapeStyle(style.tertiary)
            case .quaternary:
                style = AnyShapeStyle(style.quaternary)
            case .quinary:
                style = AnyShapeStyle(style.quinary)
            case .opacity(let opacity):
                style = AnyShapeStyle(style.opacity(opacity))
            case .blendMode(let blendMode):
                style = AnyShapeStyle(style.blendMode(blendMode))
            case .shadow(let shadowStyle):
                style = AnyShapeStyle(style.shadow(shadowStyle))
            }
        }

        self = style
    }

    // MARK: - Base Style Parsing

    private static func parseBaseStyle(_ syntax: Syntax) -> AnyShapeStyle? {
        // Try Color first (handles .red, Color.red, Color(red:green:blue:), etc.)
        if let color = Color(syntax: syntax) {
            return AnyShapeStyle(color)
        }

        // Standalone static properties require `memberAccess.base == nil`
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            let name = memberAccess.declName.baseName.text

            // Hierarchical styles
            switch name {
            case "primary":
                return AnyShapeStyle(HierarchicalShapeStyle.primary)
            case "secondary":
                return AnyShapeStyle(HierarchicalShapeStyle.secondary)
            case "tertiary":
                return AnyShapeStyle(HierarchicalShapeStyle.tertiary)
            case "quaternary":
                return AnyShapeStyle(HierarchicalShapeStyle.quaternary)
            case "quinary":
                return AnyShapeStyle(HierarchicalShapeStyle.quinary)
            default:
                break
            }

            // Semantic styles
            switch name {
            case "foreground":
                return AnyShapeStyle(ForegroundStyle())
            case "background":
                return AnyShapeStyle(BackgroundStyle())
            #if !os(watchOS) && !os(tvOS)
            case "selection":
                return AnyShapeStyle(SelectionShapeStyle.selection)
            #endif
            case "separator":
                return AnyShapeStyle(SeparatorShapeStyle.separator)
            case "tint":
                return AnyShapeStyle(TintShapeStyle.tint)
            case "placeholder":
                return AnyShapeStyle(PlaceholderTextShapeStyle.placeholder)
            case "link":
                return AnyShapeStyle(LinkShapeStyle.link)
            case "fill":
                return AnyShapeStyle(FillShapeStyle.fill)
            #if !os(visionOS)
            case "windowBackground":
                return AnyShapeStyle(WindowBackgroundShapeStyle.windowBackground)
            #endif
            default:
                break
            }

            // Materials
            switch name {
            case "ultraThinMaterial":
                return AnyShapeStyle(Material.ultraThinMaterial)
            case "thinMaterial":
                return AnyShapeStyle(Material.thinMaterial)
            case "regularMaterial":
                return AnyShapeStyle(Material.regularMaterial)
            case "thickMaterial":
                return AnyShapeStyle(Material.thickMaterial)
            case "ultraThickMaterial":
                return AnyShapeStyle(Material.ultraThickMaterial)
            #if !os(watchOS) && !os(tvOS)
            case "bar":
                return AnyShapeStyle(Material.bar)
            #endif
            default:
                break
            }
        }

        // Gradients (.linearGradient(...), .radialGradient(...), etc.)
        if let functionCall = syntax.as(FunctionCallExprSyntax.self) {
            return parseGradient(functionCall)
        }

        return nil
    }

    // MARK: - Gradient Parsing

    private static func parseGradient(_ functionCall: FunctionCallExprSyntax) -> AnyShapeStyle? {
        guard let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else {
            return nil
        }

        switch memberAccess.declName.baseName.text {
        case "linearGradient":
            return parseLinearGradient(functionCall)
        case "radialGradient":
            return parseRadialGradient(functionCall)
        case "angularGradient":
            return parseAngularGradient(functionCall)
        case "conicGradient":
            return parseConicGradient(functionCall)
        case "ellipticalGradient":
            return parseEllipticalGradient(functionCall)
        default:
            return nil
        }
    }

    private static func parseLinearGradient(_ functionCall: FunctionCallExprSyntax) -> AnyShapeStyle? {
        let startPoint: UnitPoint
        if let arg = functionCall.argument(named: "startPoint") {
            guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
            startPoint = parsed
        } else {
            startPoint = .leading
        }

        let endPoint: UnitPoint
        if let arg = functionCall.argument(named: "endPoint") {
            guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
            endPoint = parsed
        } else {
            endPoint = .trailing
        }

        if let colorsArg = functionCall.argument(named: "colors"),
           let colors = parseColorArray(colorsArg.expression) {
            return AnyShapeStyle(LinearGradient(colors: colors, startPoint: startPoint, endPoint: endPoint))
        }

        if let stopsArg = functionCall.argument(named: "stops"),
           let stops = parseStopsArray(stopsArg.expression) {
            return AnyShapeStyle(LinearGradient(stops: stops, startPoint: startPoint, endPoint: endPoint))
        }

        return nil
    }

    private static func parseRadialGradient(_ functionCall: FunctionCallExprSyntax) -> AnyShapeStyle? {
        let center: UnitPoint
        if let arg = functionCall.argument(named: "center") {
            guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
            center = parsed
        } else {
            center = .center
        }

        let startRadius: CGFloat
        if let arg = functionCall.argument(named: "startRadius") {
            guard let parsed = CGFloat(syntax: arg.expression), parsed.isFinite, parsed >= 0 else { return nil }
            startRadius = parsed
        } else {
            startRadius = 0
        }

        let endRadius: CGFloat
        if let arg = functionCall.argument(named: "endRadius") {
            guard let parsed = CGFloat(syntax: arg.expression), parsed.isFinite, parsed >= 0 else { return nil }
            endRadius = parsed
        } else {
            endRadius = 100
        }

        if let colorsArg = functionCall.argument(named: "colors"),
           let colors = parseColorArray(colorsArg.expression) {
            return AnyShapeStyle(RadialGradient(colors: colors, center: center, startRadius: startRadius, endRadius: endRadius))
        }

        if let stopsArg = functionCall.argument(named: "stops"),
           let stops = parseStopsArray(stopsArg.expression) {
            return AnyShapeStyle(RadialGradient(stops: stops, center: center, startRadius: startRadius, endRadius: endRadius))
        }

        return nil
    }

    private static func parseAngularGradient(_ functionCall: FunctionCallExprSyntax) -> AnyShapeStyle? {
        let center: UnitPoint
        if let arg = functionCall.argument(named: "center") {
            guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
            center = parsed
        } else {
            center = .center
        }

        let startAngle: Angle
        if let arg = functionCall.argument(named: "startAngle") {
            guard let parsed = Angle(syntax: arg.expression) else { return nil }
            startAngle = parsed
        } else {
            startAngle = .zero
        }

        let endAngle: Angle
        if let arg = functionCall.argument(named: "endAngle") {
            guard let parsed = Angle(syntax: arg.expression) else { return nil }
            endAngle = parsed
        } else {
            endAngle = .degrees(360)
        }

        if let colorsArg = functionCall.argument(named: "colors"),
           let colors = parseColorArray(colorsArg.expression) {
            return AnyShapeStyle(AngularGradient(colors: colors, center: center, startAngle: startAngle, endAngle: endAngle))
        }

        if let stopsArg = functionCall.argument(named: "stops"),
           let stops = parseStopsArray(stopsArg.expression) {
            return AnyShapeStyle(AngularGradient(stops: stops, center: center, startAngle: startAngle, endAngle: endAngle))
        }

        return nil
    }

    private static func parseConicGradient(_ functionCall: FunctionCallExprSyntax) -> AnyShapeStyle? {
        let center: UnitPoint
        if let arg = functionCall.argument(named: "center") {
            guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
            center = parsed
        } else {
            center = .center
        }

        let angle: Angle
        if let arg = functionCall.argument(named: "angle") {
            guard let parsed = Angle(syntax: arg.expression) else { return nil }
            angle = parsed
        } else {
            angle = .zero
        }

        if let colorsArg = functionCall.argument(named: "colors"),
           let colors = parseColorArray(colorsArg.expression) {
            return AnyShapeStyle(AngularGradient(colors: colors, center: center, angle: angle))
        }

        if let stopsArg = functionCall.argument(named: "stops"),
           let stops = parseStopsArray(stopsArg.expression) {
            return AnyShapeStyle(AngularGradient(stops: stops, center: center, angle: angle))
        }

        return nil
    }

    private static func parseEllipticalGradient(_ functionCall: FunctionCallExprSyntax) -> AnyShapeStyle? {
        let center: UnitPoint
        if let arg = functionCall.argument(named: "center") {
            guard let parsed = UnitPoint(syntax: arg.expression) else { return nil }
            center = parsed
        } else {
            center = .center
        }

        let startRadiusFraction: CGFloat
        if let arg = functionCall.argument(named: "startRadiusFraction") {
            guard let parsed = CGFloat(syntax: arg.expression), parsed.isFinite, parsed >= 0 else { return nil }
            startRadiusFraction = parsed
        } else {
            startRadiusFraction = 0
        }

        let endRadiusFraction: CGFloat
        if let arg = functionCall.argument(named: "endRadiusFraction") {
            guard let parsed = CGFloat(syntax: arg.expression), parsed.isFinite, parsed >= 0 else { return nil }
            endRadiusFraction = parsed
        } else {
            endRadiusFraction = 0.5
        }

        if let colorsArg = functionCall.argument(named: "colors"),
           let colors = parseColorArray(colorsArg.expression) {
            return AnyShapeStyle(EllipticalGradient(colors: colors, center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction))
        }

        if let stopsArg = functionCall.argument(named: "stops"),
           let stops = parseStopsArray(stopsArg.expression) {
            return AnyShapeStyle(EllipticalGradient(stops: stops, center: center, startRadiusFraction: startRadiusFraction, endRadiusFraction: endRadiusFraction))
        }

        return nil
    }

    // MARK: - Array Parsing Helpers

    private static func parseColorArray(_ syntax: some SyntaxProtocol) -> [Color]? {
        guard let arrayExpr = syntax.as(ArrayExprSyntax.self) else {
            return nil
        }

        var colors: [Color] = []
        for element in arrayExpr.elements {
            guard let color = Color(syntax: element.expression) else {
                return nil
            }
            colors.append(color)
        }
        return colors
    }

    private static func parseStopsArray(_ syntax: some SyntaxProtocol) -> [Gradient.Stop]? {
        guard let arrayExpr = syntax.as(ArrayExprSyntax.self) else {
            return nil
        }

        var stops: [Gradient.Stop] = []
        for element in arrayExpr.elements {
            guard let stop = Gradient.Stop(syntax: element.expression) else {
                return nil
            }
            stops.append(stop)
        }
        return stops
    }
}
