import SwiftUI

// MARK: - Glass

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
extension Glass: SyntaxConvertible {
    private enum GlassTransform {
        case tint(Color?)
        case interactive(Bool)
    }

    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained calls like .regular.tint(.blue).interactive()
        var transforms: [GlassTransform] = []
        var current: ModifierExpr = syntax

        while case .call(let call) = current,
              case .member(let base?, let methodName) = call.callee {
            switch methodName {
            case "tint":
                guard call.arguments.count == 1,
                      let firstArg = call.unlabeledArgument(at: 0) else {
                    return nil
                }
                if firstArg.expression.isNil {
                    transforms.append(.tint(nil))
                } else if let color = Color(syntax: firstArg.expression) {
                    transforms.append(.tint(color))
                } else {
                    return nil
                }
                current = base

            case "interactive":
                if call.arguments.isEmpty {
                    transforms.append(.interactive(true))
                } else if call.arguments.count == 1,
                          let firstArg = call.unlabeledArgument(at: 0),
                          let isInteractive = Bool(syntax: firstArg.expression) {
                    transforms.append(.interactive(isInteractive))
                } else {
                    return nil
                }
                current = base

            default:
                return nil
            }
        }

        guard case .member(.none, let name) = current else {
            return nil
        }

        var glass: Glass
        switch name {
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
    public init?(syntax: ModifierExpr) {
        // Handle simple member access like .identity
        guard case .member(.none, let name) = syntax else {
            return nil
        }

        switch name {
        case "identity": self = .identity
        default: return nil
        }
    }
}
#endif
