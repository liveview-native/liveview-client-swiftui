import SwiftUI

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

    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained style transforms (e.g., .blue.opacity(0.5).tertiary)
        // from outermost to innermost so deep chains never recurse on the call stack.
        var transforms: [StyleTransform] = []
        var current: ModifierExpr = syntax

        while true {
            if case .member(let base?, let name) = current {
                // Do not strip `.secondary`/`.tertiary`/etc. when `base` is a qualified type namespace
                // such as `Color.secondary` or `HierarchicalShapeStyle.secondary`.
                let isQualifiedStyleNamespace: Bool
                if let basePath = base.dottedIdentifierPath,
                   ModifierExpr.matchesAllowedTypePath(
                       basePath,
                       allowedTypes: ["Color", "HierarchicalShapeStyle"]
                   ) {
                    isQualifiedStyleNamespace = true
                } else {
                    isQualifiedStyleNamespace = false
                }

                if !isQualifiedStyleNamespace {
                    switch name {
                    case "secondary":
                        transforms.append(.secondary)
                        current = base
                        continue
                    case "tertiary":
                        transforms.append(.tertiary)
                        current = base
                        continue
                    case "quaternary":
                        transforms.append(.quaternary)
                        current = base
                        continue
                    case "quinary":
                        transforms.append(.quinary)
                        current = base
                        continue
                    default:
                        // Could be Color.red or similar qualified base — stop peeling.
                        break
                    }
                }
            } else if case .call(let functionCall) = current,
                      case .member(let base?, let methodName) = functionCall.callee {
                switch methodName {
                case "opacity":
                    guard functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let opacity = Double(finiteSyntax: firstArg.expression) else {
                        return nil
                    }
                    transforms.append(.opacity(opacity))
                    current = base
                    continue
                case "blendMode":
                    guard functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let blendMode = BlendMode(syntax: firstArg.expression) else {
                        return nil
                    }
                    transforms.append(.blendMode(blendMode))
                    current = base
                    continue
                case "shadow":
                    guard functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let shadowStyle = ShadowStyle(syntax: firstArg.expression) else {
                        return nil
                    }
                    transforms.append(.shadow(shadowStyle))
                    current = base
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

    private static func parseBaseStyle(_ syntax: ModifierExpr) -> AnyShapeStyle? {
        // Resolve implicit or explicitly qualified HierarchicalShapeStyle members BEFORE Color,
        // so `.primary` / `.secondary` preserve SwiftUI hierarchical foreground semantics while
        // `Color.primary` / `Color.secondary` fall through to `Color(syntax:)`.
        if let name = syntax.memberName(allowingBase: "HierarchicalShapeStyle") {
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
        }

        // Try Color (handles .red, Color.red, Color.primary, Color.secondary, Color(red:green:blue:), etc.)
        if let color = Color(syntax: syntax) {
            return AnyShapeStyle(color)
        }

        // Materials (implicit `.regularMaterial` or qualified `Material.regularMaterial`)
        if let name = syntax.memberName(allowingBase: "Material") {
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

        // Standalone semantic styles require `base == nil`
        if case .member(let base, let name) = syntax,
           base == nil {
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
        }

        // Gradients (.linearGradient(...), .radialGradient(...), etc.)
        if case .call(let functionCall) = syntax {
            return parseGradient(functionCall)
        }

        return nil
    }

    // MARK: - Gradient Parsing

    private static func parseGradient(_ functionCall: ModifierCall) -> AnyShapeStyle? {
        guard case .member(let base, let name) = functionCall.callee,
              base == nil else {
            return nil
        }

        switch name {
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

    private static func parseLinearGradient(_ functionCall: ModifierCall) -> AnyShapeStyle? {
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

    private static func parseRadialGradient(_ functionCall: ModifierCall) -> AnyShapeStyle? {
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

    private static func parseAngularGradient(_ functionCall: ModifierCall) -> AnyShapeStyle? {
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

    private static func parseConicGradient(_ functionCall: ModifierCall) -> AnyShapeStyle? {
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

    private static func parseEllipticalGradient(_ functionCall: ModifierCall) -> AnyShapeStyle? {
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

    private static func parseColorArray(_ syntax: ModifierExpr) -> [Color]? {
        guard case .array(let elements) = syntax else {
            return nil
        }

        var colors: [Color] = []
        for element in elements {
            guard let color = Color(syntax: element) else {
                return nil
            }
            colors.append(color)
        }
        return colors
    }

    private static func parseStopsArray(_ syntax: ModifierExpr) -> [Gradient.Stop]? {
        guard case .array(let elements) = syntax else {
            return nil
        }

        var stops: [Gradient.Stop] = []
        for element in elements {
            guard let stop = Gradient.Stop(syntax: element) else {
                return nil
            }
            stops.append(stop)
        }
        return stops
    }
}
