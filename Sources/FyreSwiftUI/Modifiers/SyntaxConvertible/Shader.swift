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

        // Verify this is a ShaderLibrary call by checking the base:
        // ShaderLibrary.shaderName(...) or ShaderLibrary.default.shaderName(...)
        guard let basePath = base.dottedIdentifierPath,
              ModifierExpr.matchesAllowedTypePath(
                  basePath,
                  allowedTypes: ["ShaderLibrary", "ShaderLibrary.default"]
              ) else {
            return nil
        }

        // Parse unlabeled shader arguments
        var arguments: [Shader.Argument] = []
        arguments.reserveCapacity(functionCall.arguments.count)
        for arg in functionCall.arguments {
            guard arg.label == nil,
                  let argument = Shader.Argument(syntax: arg.expression) else {
                // If we can't parse an argument, fail the whole shader
                return nil
            }
            arguments.append(argument)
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
        // Handle simple member access for properties like .boundingRect / Shader.Argument.boundingRect
        if let name = syntax.memberName(allowingBase: "Shader.Argument") {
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
              let methodName = functionCall.callee.memberName(allowingBase: "Shader.Argument") else {
            return nil
        }

        let args = functionCall.arguments
        guard args.allSatisfy({ $0.label == nil }) else {
            return nil
        }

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
            colors.reserveCapacity(elements.count)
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
        guard let doubleValue = Double(finiteSyntax: syntax) else {
            return nil
        }
        let floatValue = Float(doubleValue)
        guard floatValue.isFinite else {
            return nil
        }
        self = floatValue
    }
}
