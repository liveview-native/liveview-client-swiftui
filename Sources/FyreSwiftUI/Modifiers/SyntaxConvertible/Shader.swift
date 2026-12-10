import SwiftUI

#if !os(watchOS)
extension Shader: SyntaxConvertible {
    /// Parses Shader syntax from ShaderLibrary member access.
    /// Examples:
    /// - `ShaderLibrary.myShader()`
    /// - `ShaderLibrary.myShader(.float(1.0), .color(.red))`
    /// - `ShaderLibrary.default.myShader()`
    public init?(syntax: ModifierExpr) {
        // Shader is created via ShaderLibrary.shaderName(...args...)
        // The syntax is a function call on a member access of ShaderLibrary
        guard case .call(let functionCall) = syntax,
              case .member(let base, let shaderName) = functionCall.callee,
              let base else {
            return nil
        }

        // Verify this is a ShaderLibrary call by checking the base
        // Can be ShaderLibrary.shaderName() or ShaderLibrary.default.shaderName()
        let isShaderLibrary: Bool
        switch base {
        case .identifier("ShaderLibrary"):
            isShaderLibrary = true
        case .member(let innerBase, _):
            isShaderLibrary = innerBase?.identifierName == "ShaderLibrary"
        default:
            isShaderLibrary = false
        }

        guard isShaderLibrary else {
            return nil
        }

        // Parse arguments
        var arguments: [Shader.Argument] = []
        for arg in functionCall.arguments {
            if let argument = Shader.Argument(syntax: arg.expression) {
                arguments.append(argument)
            } else {
                // If we can't parse an argument, fail the whole shader
                return nil
            }
        }

        // Create the shader function and shader
        let function = ShaderFunction(library: .default, name: shaderName)
        self.init(function: function, arguments: arguments)
    }
}

extension Shader.Argument: SyntaxConvertible {
    /// Parses Shader.Argument from syntax.
    /// Examples:
    /// - `.float(1.0)`
    /// - `.float2(0.5, 0.5)`
    /// - `.color(.red)`
    /// - `.colorArray([.red, .blue])`
    /// - `.boundingRect`
    public init?(syntax: ModifierExpr) {
        // Handle simple member access for properties like .boundingRect
        if case .member(let base, let name) = syntax,
           base == nil {
            switch name {
            case "boundingRect":
                self = .boundingRect
                return
            default:
                return nil
            }
        }

        // Handle function calls like .float(1.0), .color(.red)
        guard case .call(let functionCall) = syntax,
              case .member(let base, let methodName) = functionCall.callee,
              base == nil else {
            return nil
        }

        let args = functionCall.arguments

        switch methodName {
        case "float":
            guard args.count == 1,
                  let value = Float(syntax: args[0].expression) else {
                return nil
            }
            self = .float(value)

        case "float2":
            guard args.count == 2,
                  let x = Float(syntax: args[0].expression),
                  let y = Float(syntax: args[1].expression) else {
                return nil
            }
            self = .float2(x, y)

        case "float3":
            guard args.count == 3,
                  let x = Float(syntax: args[0].expression),
                  let y = Float(syntax: args[1].expression),
                  let z = Float(syntax: args[2].expression) else {
                return nil
            }
            self = .float3(x, y, z)

        case "float4":
            guard args.count == 4,
                  let x = Float(syntax: args[0].expression),
                  let y = Float(syntax: args[1].expression),
                  let z = Float(syntax: args[2].expression),
                  let w = Float(syntax: args[3].expression) else {
                return nil
            }
            self = .float4(x, y, z, w)

        case "color":
            guard args.count == 1,
                  let color = Color(syntax: args[0].expression) else {
                return nil
            }
            self = .color(color)

        case "colorArray":
            guard args.count == 1,
                  case .array(let elements) = args[0].expression else {
                return nil
            }
            var colors: [Color] = []
            for element in elements {
                guard let color = Color(syntax: element) else {
                    return nil
                }
                colors.append(color)
            }
            self = .colorArray(colors)

        case "data":
            // Data arguments cannot be parsed from syntax
            return nil

        case "image":
            // Image arguments require a SwiftUI.Image which can't easily be parsed from syntax
            return nil

        default:
            return nil
        }
    }
}
#endif

extension Float: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let doubleValue = Double(syntax: syntax), !doubleValue.isNaN else {
            return nil
        }
        let floatValue = Float(doubleValue)
        guard !floatValue.isNaN else {
            return nil
        }
        self = floatValue
    }
}
