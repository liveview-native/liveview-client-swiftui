import SwiftUI

/// Applies a Liquid Glass effect on iOS/macOS/tvOS/watchOS 26+, degrading gracefully
/// to a translucent material background (or passthrough for `.identity`) on earlier OS
/// versions and visionOS.
public enum GlassEffectModifier: @unchecked Sendable {
    public enum BaseStyle: String, Sendable, Equatable {
        case regular
        case clear
        case identity
    }

    public enum Transform: Sendable, Equatable {
        case tint(Color?)
        case interactive(Bool)
    }

    public struct Spec: Sendable, Equatable, SyntaxConvertible {
        public let base: BaseStyle
        public let transforms: [Transform]

        public init(base: BaseStyle = .regular, transforms: [Transform] = []) {
            self.base = base
            self.transforms = transforms
        }

        public init?(syntax: ModifierExpr) {
            // Iteratively peel chained calls like .regular.tint(.blue).interactive()
            var reversedTransforms: [Transform] = []
            var current: ModifierExpr = syntax

            while case .call(let call) = current,
                  case .member(let base?, let methodName) = call.callee
            {
                switch methodName {
                case "tint":
                    guard call.arguments.count == 1,
                          let firstArg = call.unlabeledArgument(at: 0)
                    else {
                        return nil
                    }
                    if firstArg.expression.isNil {
                        reversedTransforms.append(.tint(nil))
                    } else if let color = Color(syntax: firstArg.expression) {
                        reversedTransforms.append(.tint(color))
                    } else {
                        return nil
                    }
                    current = base

                case "interactive":
                    if call.arguments.isEmpty {
                        reversedTransforms.append(.interactive(true))
                    } else if call.arguments.count == 1,
                              let firstArg = call.unlabeledArgument(at: 0),
                              let isInteractive = Bool(syntax: firstArg.expression)
                    {
                        reversedTransforms.append(.interactive(isInteractive))
                    } else {
                        return nil
                    }
                    current = base

                default:
                    return nil
                }
            }

            guard let name = current.memberName(allowingBase: "Glass") else {
                return nil
            }

            switch name {
            case "regular":
                self.base = .regular
            case "clear":
                self.base = .clear
            case "identity":
                self.base = .identity
            default:
                return nil
            }
            self.transforms = reversedTransforms.reversed()
        }

        public var tintColor: Color? {
            var resolved: Color?
            for transform in transforms {
                if case .tint(let color) = transform {
                    resolved = color
                }
            }
            return resolved
        }

        public var isInteractive: Bool {
            var resolved = false
            for transform in transforms {
                if case .interactive(let isEnabled) = transform {
                    resolved = isEnabled
                }
            }
            return resolved
        }

        #if !os(visionOS)
        @available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
        public func makeSwiftUIGlass() -> SwiftUI.Glass {
            var glass: SwiftUI.Glass
            switch base {
            case .regular:
                glass = .regular
            case .clear:
                glass = .clear
            case .identity:
                glass = .identity
            }

            for transform in transforms {
                switch transform {
                case .tint(let color):
                    glass = glass.tint(color)
                case .interactive(let isEnabled):
                    glass = glass.interactive(isEnabled)
                }
            }
            return glass
        }
        #endif
    }

    case glassEffect(Spec, in: AnyShape?)
}

extension GlassEffectModifier: RuntimeViewModifier {
    public static var baseName: String { "glassEffect" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["in"], maxUnlabeled: 1, modifier: "GlassEffectModifier")

        let spec: Spec = try syntax.parseDefaultUnlabeledArgument(
            at: 0,
            name: "glass",
            default: Spec(base: .regular),
            modifier: "GlassEffectModifier"
        )

        let shape: AnyShape?
        if let shapeArg = syntax.argument(named: "in") {
            guard let parsedShape = AnyShape(syntax: shapeArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "GlassEffectModifier",
                    argument: "in",
                    reason: "could not parse '\(shapeArg.expression.boundedDescription())' as AnyShape"
                )
            }
            shape = parsedShape
        } else {
            shape = nil
        }

        self = .glassEffect(spec, in: shape)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .glassEffect(let spec, in: let shape):
            #if !os(visionOS)
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
                let glass = spec.makeSwiftUIGlass()
                if let shape {
                    _content.glassEffect(glass, in: shape)
                } else {
                    _content.glassEffect(glass)
                }
            } else {
                fallbackBody(content: _content, spec: spec, shape: shape)
            }
            #else
            fallbackBody(content: _content, spec: spec, shape: shape)
            #endif
        }
    }

    @ViewBuilder
    internal func fallbackBody<V: View>(content: V, spec: Spec, shape: AnyShape?) -> some View {
        switch spec.base {
        case .identity:
            content
        case .regular, .clear:
            let fallbackShape = shape ?? AnyShape(Capsule())
            content.background(.regularMaterial, in: fallbackShape)
        }
    }
}
