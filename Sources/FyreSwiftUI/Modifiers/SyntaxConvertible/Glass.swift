import SwiftUI
import SwiftSyntax

// MARK: - Glass

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
extension Glass: SyntaxConvertible {
    private enum GlassTransform {
        case tint(Color?)
        case interactive(Bool)
    }

    public init?(syntax: some SyntaxProtocol) {
        // Iteratively peel chained calls like .regular.tint(.blue).interactive()
        var transforms: [GlassTransform] = []
        var current: Syntax = Syntax(syntax)

        while let functionCall = current.as(FunctionCallExprSyntax.self),
              let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self),
              let base = memberAccess.base {
            let methodName = memberAccess.declName.baseName.text
            switch methodName {
            case "tint":
                guard functionCall.arguments.count == 1,
                      let firstArg = functionCall.unlabeledArgument(at: 0) else {
                    return nil
                }
                if firstArg.expression.is(NilLiteralExprSyntax.self) {
                    transforms.append(.tint(nil))
                } else if let color = Color(syntax: firstArg.expression) {
                    transforms.append(.tint(color))
                } else {
                    return nil
                }
                current = Syntax(base)

            case "interactive":
                if functionCall.arguments.isEmpty {
                    transforms.append(.interactive(true))
                } else if functionCall.arguments.count == 1,
                          let firstArg = functionCall.unlabeledArgument(at: 0),
                          let isInteractive = Bool(syntax: firstArg.expression) {
                    transforms.append(.interactive(isInteractive))
                } else {
                    return nil
                }
                current = Syntax(base)

            default:
                return nil
            }
        }

        guard let memberAccess = current.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else {
            return nil
        }

        var glass: Glass
        switch memberAccess.declName.baseName.text {
        case "clear":
            glass = .clear
        case "identity":
            glass = .identity
        case "regular":
            glass = .regular
        default:
            return nil
        }

        for transform in transforms.reversed() {
            switch transform {
            case .tint(let color):
                glass = glass.tint(color)
            case .interactive(let isInteractive):
                glass = glass.interactive(isInteractive)
            }
        }

        self = glass
    }
}
#endif

// MARK: - GlassEffectTransition

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
extension GlassEffectTransition: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle simple member access like .identity
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else {
            return nil
        }

        switch memberAccess.declName.baseName.text {
        case "identity": self = .identity
        default: return nil
        }
    }
}
#endif
