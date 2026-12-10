import SwiftUI
import SwiftSyntax

extension AnyShape: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let shape = Self._parse(syntax: syntax) else { return nil }
        self = shape
    }

    private static func _parse(syntax: some SyntaxProtocol) -> AnyShape? {
        // Handle simple member access (e.g., .circle, .rect)
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            switch memberAccess.declName.baseName.text {
            case "buttonBorder":
                return AnyShape(.buttonBorder)
            case "capsule":
                return AnyShape(.capsule)
            case "circle":
                return AnyShape(.circle)
            case "containerRelative":
                return AnyShape(.containerRelative)
            case "ellipse":
                return AnyShape(.ellipse)
            case "rect":
                return AnyShape(.rect)
            default:
                return nil
            }
        }

        // Handle function calls (e.g., .rect(cornerRadius: 10), .capsule(style: .continuous))
        if let functionCall = syntax.as(FunctionCallExprSyntax.self),
           let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            let functionName = memberAccess.declName.baseName.text

            switch functionName {
            case "capsule":
                // .capsule(style: RoundedCornerStyle)
                let style: RoundedCornerStyle
                if let styleArg = functionCall.argument(named: "style") {
                    guard let parsed = RoundedCornerStyle(syntax: styleArg.expression) else {
                        return nil
                    }
                    style = parsed
                } else {
                    guard functionCall.arguments.isEmpty else { return nil }
                    style = .circular
                }
                return AnyShape(Capsule(style: style))

            case "rect":
                return parseRect(from: functionCall)

            default:
                return nil
            }
        }

        return nil
    }

    private static func parseNonNegativeFiniteRadius(_ arg: LabeledExprSyntax) -> CGFloat? {
        guard let value = CGFloat(syntax: arg.expression),
              value.isFinite,
              value >= 0 else {
            return nil
        }
        return value
    }

    private static func parseRect(from functionCall: FunctionCallExprSyntax) -> AnyShape? {
        let args = functionCall.arguments

        let hasCornerRadius = args.contains { $0.label?.text == "cornerRadius" }
        let hasCornerSize = args.contains { $0.label?.text == "cornerSize" }
        let hasCornerRadii = args.contains { $0.label?.text == "cornerRadii" }
        let hasUnevenCornerRadius = args.contains {
            let label = $0.label?.text
            return label == "topLeadingRadius"
                || label == "bottomLeadingRadius"
                || label == "bottomTrailingRadius"
                || label == "topTrailingRadius"
        }

        let style: RoundedCornerStyle
        if let styleArg = functionCall.argument(named: "style") {
            guard let parsedStyle = RoundedCornerStyle(syntax: styleArg.expression) else {
                return nil
            }
            style = parsedStyle
        } else {
            style = .circular
        }

        if hasCornerRadius {
            guard let cornerRadiusArg = functionCall.argument(named: "cornerRadius"),
                  let cornerRadius = parseNonNegativeFiniteRadius(cornerRadiusArg) else {
                return nil
            }
            return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: style))
        }

        if hasCornerSize {
            guard let cornerSize: CGSize = functionCall.argument(named: "cornerSize"),
                  cornerSize.width.isFinite, cornerSize.width >= 0,
                  cornerSize.height.isFinite, cornerSize.height >= 0 else {
                return nil
            }
            return AnyShape(RoundedRectangle(cornerSize: cornerSize, style: style))
        }

        if hasCornerRadii {
            guard let cornerRadii: RectangleCornerRadii = functionCall.argument(named: "cornerRadii") else {
                return nil
            }
            return AnyShape(UnevenRoundedRectangle(cornerRadii: cornerRadii, style: style))
        }

        if hasUnevenCornerRadius {
            var topLeading: CGFloat = 0
            var bottomLeading: CGFloat = 0
            var bottomTrailing: CGFloat = 0
            var topTrailing: CGFloat = 0

            if let arg = functionCall.argument(named: "topLeadingRadius") {
                guard let v = parseNonNegativeFiniteRadius(arg) else { return nil }
                topLeading = v
            }
            if let arg = functionCall.argument(named: "bottomLeadingRadius") {
                guard let v = parseNonNegativeFiniteRadius(arg) else { return nil }
                bottomLeading = v
            }
            if let arg = functionCall.argument(named: "bottomTrailingRadius") {
                guard let v = parseNonNegativeFiniteRadius(arg) else { return nil }
                bottomTrailing = v
            }
            if let arg = functionCall.argument(named: "topTrailingRadius") {
                guard let v = parseNonNegativeFiniteRadius(arg) else { return nil }
                topTrailing = v
            }

            let cornerRadii = RectangleCornerRadii(
                topLeading: topLeading,
                bottomLeading: bottomLeading,
                bottomTrailing: bottomTrailing,
                topTrailing: topTrailing
            )
            return AnyShape(UnevenRoundedRectangle(cornerRadii: cornerRadii, style: style))
        }

        // Plain .rect() with zero arguments
        guard args.isEmpty else { return nil }
        return AnyShape(.rect)
    }
}
