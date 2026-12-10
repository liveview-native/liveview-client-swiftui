import Foundation
import SwiftParser
import SwiftSyntax

// MARK: - Model Types

struct MethodParameter: Sendable {
    let label: String?
    let name: String
    let type: String
    let defaultValue: String?
    let isOptional: Bool
}

struct MethodSignature: Sendable {
    let name: String
    let parameters: [MethodParameter]
    let returnType: String
    let availability: String?
}

struct ModifierDefinition: Sendable {
    let baseName: String
    let signatures: [MethodSignature]
}

// MARK: - Interface Parser

final class SwiftInterfaceParser {
    func parseModifiers(from fileContent: String) -> [ModifierDefinition] {
        let syntax = Parser.parse(source: fileContent)
        let visitor = ModifierExtractionVisitor(viewMode: .sourceAccurate)
        visitor.walk(syntax)

        var methodsByName: [String: [MethodSignature]] = [:]
        for method in visitor.methods {
            methodsByName[method.name, default: []].append(method)
        }

        return methodsByName.map { name, signatures in
            ModifierDefinition(baseName: name, signatures: signatures)
        }.sorted { $0.baseName < $1.baseName }
    }
}

final class ModifierExtractionVisitor: SyntaxVisitor {
    var methods: [MethodSignature] = []
    private var currentAvailability: String?

    override func visit(_ node: AttributeSyntax) -> SyntaxVisitorContinueKind {
        if node.attributeName.trimmedDescription == "available" {
            currentAvailability = node.trimmedDescription
        }
        return .visitChildren
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        let methodName = node.name.text

        var parameters: [MethodParameter] = []
        for param in node.signature.parameterClause.parameters {
            let label = param.firstName.text == "_" ? nil : param.firstName.text
            let name = param.secondName?.text ?? param.firstName.text
            let type = param.type.trimmedDescription
            let defaultValue = param.defaultValue?.value.trimmedDescription
            let isOptional = type.hasSuffix("?")

            parameters.append(MethodParameter(
                label: label,
                name: name,
                type: type,
                defaultValue: defaultValue,
                isOptional: isOptional
            ))
        }

        let returnType = node.signature.returnClause?.type.trimmedDescription ?? "Void"

        methods.append(MethodSignature(
            name: methodName,
            parameters: parameters,
            returnType: returnType,
            availability: currentAvailability
        ))

        currentAvailability = nil
        return .skipChildren
    }
}

// MARK: - Code Generator

/// Generates non-generic `RuntimeViewModifier` implementations for `FyreSwiftUI`.
///
/// Generated modifiers:
/// - Import `SwiftUI`, `SwiftSyntax`, and `FyreBridge`
/// - Conform directly to non-generic `RuntimeViewModifier`
/// - Use non-generic `ViewReference` for view-builder slots and `FyreNode` / `FyreTabSession`
///   when runtime environment access is required
final class ModifierCodeGenerator {
    func generateFileHeader(sourceFilePath: String) -> String {
        """
        // Generated from: \(sourceFilePath)
        // Date: \(ISO8601DateFormatter().string(from: Date()))

        import SwiftUI
        import SwiftSyntax
        import FyreBridge

        // MARK: - Generated Modifiers
        """
    }

    func generateModifierEnum(for definition: ModifierDefinition) -> String {
        let enumName = uppercasedFirst(definition.baseName) + "Modifier"
        var code = """
        /// Generated modifier enum for `\(definition.baseName)`.
        /// Conforms directly to non-generic `RuntimeViewModifier` (use `@Environment(FyreNode.self)`
        /// and `@Environment(FyreTabSession.self)` in custom body views when runtime access is needed).
        public enum \(enumName): @unchecked Sendable {

        """

        // Generate enum cases
        for (index, signature) in definition.signatures.enumerated() {
            let caseName = generateCaseName(for: signature, index: index)
            let caseParams = signature.parameters.map { param in
                let mapped = mapParameterType(param.type)
                return "\(mapped)"
            }.joined(separator: ", ")

            if caseParams.isEmpty {
                code += "    case \(caseName)\n"
            } else {
                code += "    case \(caseName)(\(caseParams))\n"
            }
        }

        code += "}\n\n"

        // Generate non-generic RuntimeViewModifier conformance
        code += """
        extension \(enumName): RuntimeViewModifier {
            public static var baseName: String { "\(definition.baseName)" }

        """

        code += generateInit(for: definition, enumName: enumName)
        code += "\n"
        code += generateBody(for: definition)
        code += "}\n"

        return code
    }

    private func generateCaseName(for signature: MethodSignature, index: Int) -> String {
        if signature.parameters.isEmpty {
            return "identity"
        }

        let paramNames = signature.parameters.map { param in
            param.label ?? param.name
        }

        return paramNames.joined(separator: "And") + (index > 0 ? "\(index)" : "")
    }

    private func generateInit(for definition: ModifierDefinition, enumName: String) -> String {
        var code = """
            public init(syntax: FunctionCallExprSyntax) throws {
                var errors: [Error] = []

        """

        for (index, signature) in definition.signatures.enumerated() {
            let caseName = generateCaseName(for: signature, index: index)
            code += "        do {\n"

            if signature.parameters.isEmpty {
                code += "            guard syntax.arguments.isEmpty else {\n"
                code += "                throw ModifierParseError.unexpectedArgumentCount(modifier: \"\(enumName)\", expected: [0], found: syntax.arguments.count)\n"
                code += "            }\n"
                code += "            self = .\(caseName)\n"
                code += "            return\n"
            } else {
                var parsedVars: [String] = []
                for (paramIndex, param) in signature.parameters.enumerated() {
                    let varName = "value\(paramIndex)"
                    parsedVars.append(varName)

                    let argAccess: String
                    if let label = param.label {
                        argAccess = "syntax.argument(named: \"\(label)\")"
                    } else {
                        argAccess = "(syntax.arguments.count > \(paramIndex) ? syntax.arguments[\(paramIndex)] : nil)"
                    }

                    let mappedType = mapParameterType(param.type)
                    let nonOptionalType = mappedType.hasSuffix("?") ? String(mappedType.dropLast()) : mappedType

                    if param.isOptional {
                        code += "            let \(varName): \(mappedType) = \(argAccess).flatMap({ \(nonOptionalType)(syntax: $0.expression) })\n"
                    } else if let defaultValue = param.defaultValue {
                        code += "            let \(varName): \(nonOptionalType) = \(argAccess).flatMap({ \(nonOptionalType)(syntax: $0.expression) }) ?? \(defaultValue)\n"
                    } else {
                        code += "            guard let \(varName) = \(argAccess).flatMap({ \(nonOptionalType)(syntax: $0.expression) }) else {\n"
                        code += "                throw ModifierParseError.missingRequiredArgument(modifier: \"\(enumName)\", argument: \"\(param.name)\")\n"
                        code += "            }\n"
                    }
                }

                let caseArgs = parsedVars.joined(separator: ", ")
                code += "            self = .\(caseName)(\(caseArgs))\n"
                code += "            return\n"
            }

            code += "        } catch {\n"
            code += "            errors.append(error)\n"
            code += "        }\n"
        }

        code += """
                throw ModifierParseError.noMatchingVariant(modifier: "\(enumName)", errors: errors)
            }
        """

        return code
    }

    private func generateBody(for definition: ModifierDefinition) -> String {
        var code = """
            @ViewBuilder
            public func body(content _content: Content) -> some View {
                switch self {

        """

        for (index, signature) in definition.signatures.enumerated() {
            let caseName = generateCaseName(for: signature, index: index)

            if signature.parameters.isEmpty {
                code += "        case .\(caseName):\n"
                code += "            _content.\(definition.baseName)()\n"
            } else {
                let caseBindings = signature.parameters.enumerated().map { idx, _ in
                    "let value\(idx)"
                }.joined(separator: ", ")

                code += "        case .\(caseName)(\(caseBindings)):\n"

                let methodArgs = signature.parameters.enumerated().map { idx, param -> String in
                    let isViewRef = mapParameterType(param.type).hasPrefix("ViewReference")
                    let valueExpr = isViewRef ? "{ value\(idx) }" : "value\(idx)"
                    if let label = param.label {
                        return "\(label): \(valueExpr)"
                    }
                    return valueExpr
                }.joined(separator: ", ")

                code += "            _content.\(definition.baseName)(\(methodArgs))\n"
            }
        }

        code += """
                }
            }

        """

        return code
    }

    private func mapParameterType(_ rawType: String) -> String {
        let isOptional = rawType.hasSuffix("?")
        let stripped = isOptional ? String(rawType.dropLast()) : rawType
        let simplified = simplifyType(stripped)

        // Map view-builder closures and generic View parameters to non-generic ViewReference
        if stripped.contains("->") && (stripped.contains("View") || stripped.contains("Content") || stripped.contains("Label")) {
            return isOptional ? "ViewReference?" : "ViewReference"
        }
        if simplified == "View" || simplified == "AnyView" {
            return isOptional ? "ViewReference?" : "ViewReference"
        }

        return isOptional ? "\(simplified)?" : simplified
    }

    private func simplifyType(_ type: String) -> String {
        let components = type.components(separatedBy: ".")
        return components.last ?? type
    }

    private func uppercasedFirst(_ value: String) -> String {
        guard let first = value.first else { return value }
        return first.uppercased() + value.dropFirst()
    }
}

// MARK: - Main Executable

@main
struct ModifierGenerator {
    private static func writeLine(_ text: String = "") {
        fputs("\(text)\n", stdout)
    }

    static func main() {
        let arguments = CommandLine.arguments

        guard arguments.count == 2 else {
            fputs("Usage: modifier-generator <path-to-swiftinterface-file>\n", stderr)
            exit(1)
        }

        let filePath = arguments[1]

        guard FileManager.default.fileExists(atPath: filePath) else {
            fputs("Error: File not found at path: \(filePath)\n", stderr)
            exit(1)
        }

        guard let fileContent = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            fputs("Error: Could not read file at path: \(filePath)\n", stderr)
            exit(1)
        }

        let parser = SwiftInterfaceParser()
        let modifiers = parser.parseModifiers(from: fileContent)

        let generator = ModifierCodeGenerator()

        writeLine(generator.generateFileHeader(sourceFilePath: filePath))
        writeLine()

        for modifier in modifiers {
            writeLine(generator.generateModifierEnum(for: modifier))
            writeLine()
        }
    }
}
