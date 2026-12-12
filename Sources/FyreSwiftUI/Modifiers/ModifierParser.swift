import Foundation
import Observation
import os
import SwiftUI

private let modifierLogger = Logger(subsystem: "dev.fyre.swiftui", category: "modifiers")

/// Parses SwiftUI modifier syntax strings into typed modifier collections using
/// O(1) lookups against a ``FyreElementRegistry``, backed by a bounded LRU cache.
@Observable
@MainActor
public final class ModifierParser {
    /// Default maximum number of cached modifier strings.
    public nonisolated static let maxCacheEntries = 512

    /// Maximum allowed UTF-8 byte length for a single `style="..."` string.
    public nonisolated static let maxInputBytes = 32_768

    /// Maximum number of modifiers extracted from a single `style="..."` string.
    public nonisolated static let maxModifiersPerStyle = 128

    private let registry: FyreElementRegistry

    @ObservationIgnored
    private var cache: LRUCache

    @ObservationIgnored
    private var cachedRegistryGeneration: UInt64

    private static var defaultStaticRegistry: FyreElementRegistry?
    private static var defaultStaticParser: ModifierParser?

    public init(registry: FyreElementRegistry, maxCacheEntries: Int = ModifierParser.maxCacheEntries) {
        self.registry = registry
        self.cache = LRUCache(capacity: max(1, maxCacheEntries))
        self.cachedRegistryGeneration = registry.modifierGeneration
    }

    /// Number of entries currently stored in the parser cache.
    public var cacheCount: Int {
        cache.count
    }

    /// Removes all cached modifier parse results.
    public func clearCache() {
        cache.removeAll()
    }

    /// Static parsing method for contexts where `@Environment(ModifierParser.self)` is unavailable.
    /// Uses a bounded static `ModifierParser` cache when `registry` is `nil` (or matches the default static registry).
    public static func parseStatic(
        _ input: String,
        registry: FyreElementRegistry? = nil
    ) -> ParsedModifierCollection {
        if let registry {
            if let defaultRegistry = defaultStaticRegistry, registry === defaultRegistry,
               let parser = defaultStaticParser {
                return parser.parse(input)
            }
            return parseUncached(input, registry: registry)
        }

        if let parser = defaultStaticParser {
            return parser.parse(input)
        }
        let standard = defaultStaticRegistry ?? FyreElementRegistry.standard()
        defaultStaticRegistry = standard
        let parser = ModifierParser(registry: standard)
        defaultStaticParser = parser
        return parser.parse(input)
    }

    /// Static parsing method that resolves `attr(...)` expressions against `node` when present.
    /// Fast-paths directly through the static LRU cache when `node == nil` or `!input.contains("attr(")`.
    public static func parseStatic(
        _ input: String,
        resolvingAttributesOf node: FyreNode?,
        registry: FyreElementRegistry? = nil
    ) -> ParsedModifierCollection {
        guard let node, input.contains("attr(") else {
            return parseStatic(input, registry: registry)
        }
        let activeRegistry: FyreElementRegistry
        if let registry {
            activeRegistry = registry
        } else {
            let standard = defaultStaticRegistry ?? FyreElementRegistry.standard()
            defaultStaticRegistry = standard
            activeRegistry = standard
        }
        return parseUncached(input, resolvingAttributesOf: node, registry: activeRegistry)
    }

    /// Static parsing method for pre-split VSS modifier statement arrays.
    public static func parseStatic(
        statements: [String],
        resolvingAttributesOf node: FyreNode? = nil,
        registry: FyreElementRegistry? = nil
    ) -> ParsedModifierCollection {
        if let registry {
            if let defaultRegistry = defaultStaticRegistry, registry === defaultRegistry,
               let parser = defaultStaticParser {
                return parser.parse(statements: statements, resolvingAttributesOf: node)
            }
            return ModifierParser(
                registry: registry,
                maxCacheEntries: max(1, min(statements.count, Self.maxCacheEntries))
            ).parse(statements: statements, resolvingAttributesOf: node)
        }

        if let parser = defaultStaticParser {
            return parser.parse(statements: statements, resolvingAttributesOf: node)
        }
        let standard = defaultStaticRegistry ?? FyreElementRegistry.standard()
        defaultStaticRegistry = standard
        let parser = ModifierParser(registry: standard)
        defaultStaticParser = parser
        return parser.parse(statements: statements, resolvingAttributesOf: node)
    }

    /// Static convenience helper that parses `node`'s effective style, preferring
    /// `node.resolvedStyleStatements` when non-nil and falling back to `node.style`.
    public static func parseStatic(
        for node: FyreNode,
        registry: FyreElementRegistry? = nil
    ) -> ParsedModifierCollection {
        if let statements = node.resolvedStyleStatements {
            return parseStatic(statements: statements, resolvingAttributesOf: node, registry: registry)
        }
        if let style = node.style, !style.isEmpty {
            return parseStatic(style, resolvingAttributesOf: node, registry: registry)
        }
        return ParsedModifierCollection(modifiers: [])
    }

    /// Parses an input modifier syntax string into a collection of modifiers,
    /// returning a cached result when available.
    public func parse(_ input: String) -> ParsedModifierCollection {
        // Reject oversized inputs BEFORE touching the LRU cache so multi-megabyte
        // adversarial style strings are never retained as cache keys.
        let byteCount = input.utf8.count
        if byteCount > Self.maxInputBytes {
            return Self.makeOversizedResult(input: input, byteCount: byteCount)
        }

        if cachedRegistryGeneration != registry.modifierGeneration {
            cache.removeAll()
            cachedRegistryGeneration = registry.modifierGeneration
        }
        if let cached = cache.get(input) {
            return cached
        }
        let result = Self.parseUncached(input, registry: registry)
        cache.set(result, forKey: input)
        return result
    }

    /// Parses an input modifier syntax string into a collection of modifiers, resolving
    /// dynamic `attr(...)` expressions against `node` when present.
    ///
    /// Fast-paths directly through the LRU cache when `node == nil` or `!input.contains("attr(")`.
    public func parse(
        _ input: String,
        resolvingAttributesOf node: FyreNode?
    ) -> ParsedModifierCollection {
        guard let node, input.contains("attr(") else {
            return parse(input)
        }
        return Self.parseUncached(input, resolvingAttributesOf: node, registry: registry)
    }

    /// Parses pre-split VSS modifier statements independently so each statement hits the
    /// O(1) LRU cache, tagging each modifier with its originating `statementIndex` for
    /// VSS 1.0 §11 cross-statement context-specific modifier partitioning.
    public func parse(
        statements: [String],
        resolvingAttributesOf node: FyreNode? = nil
    ) -> ParsedModifierCollection {
        guard !statements.isEmpty else {
            return ParsedModifierCollection(modifiers: [])
        }
        if statements.count == 1 {
            let only = statements[0]
            guard !only.isEmpty else {
                return ParsedModifierCollection(modifiers: [])
            }
            return parse(only, resolvingAttributesOf: node)
        }

        var combined: [ParsedModifier] = []
        combined.reserveCapacity(min(statements.count, Self.maxModifiersPerStyle))
        var combinedParseIssues: [ModifierResolutionIssue] = []
        var didTruncate = false

        for (statementIdx, statement) in statements.enumerated() {
            if statement.isEmpty || statement.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
                continue
            }

            let subResult = parse(statement, resolvingAttributesOf: node)
            let remaining = Self.maxModifiersPerStyle - combined.count

            if remaining <= 0 {
                if !subResult.modifiers.isEmpty {
                    didTruncate = true
                    break
                }
                Self.appendBoundedIssues(subResult.parseIssues, into: &combinedParseIssues)
                continue
            }

            Self.appendBoundedIssues(subResult.parseIssues, into: &combinedParseIssues)

            if subResult.modifiers.count > remaining {
                for modifier in subResult.modifiers.prefix(remaining) {
                    combined.append(modifier.withStatementIndex(statementIdx))
                }
                didTruncate = true
                break
            } else {
                for modifier in subResult.modifiers {
                    combined.append(modifier.withStatementIndex(statementIdx))
                }
            }
        }

        if didTruncate {
            let preview = String(statements.joined(separator: "; ").prefix(80))
            let issue = ModifierResolutionIssue(
                code: "FYRE-MOD-004",
                name: "style",
                rawSyntax: preview,
                message: "Resolved style statements exceeded maximum of \(Self.maxModifiersPerStyle) modifiers — truncated.",
                hint: "Limit total resolved modifiers on a single element to at most \(Self.maxModifiersPerStyle)."
            )
            modifierLogger.warning("\(issue.message, privacy: .public)")
            if combinedParseIssues.count < ModifierSyntaxParser.maxParseIssues {
                combinedParseIssues.append(issue)
            } else if !combinedParseIssues.isEmpty {
                combinedParseIssues[combinedParseIssues.count - 1] = issue
            }
        }

        return ParsedModifierCollection(
            modifiers: combined,
            parseIssues: combinedParseIssues,
            allowsCrossStatementContextPartitioning: true
        )
    }

    /// Parses the effective style of `node`, preferring engine-pre-resolved VSS statements
    /// (`node.resolvedStyleStatements`) when non-nil and falling back to raw `node.style`.
    public func parse(for node: FyreNode) -> ParsedModifierCollection {
        if let statements = node.resolvedStyleStatements {
            return parse(statements: statements, resolvingAttributesOf: node)
        }
        if let style = node.style, !style.isEmpty {
            return parse(style, resolvingAttributesOf: node)
        }
        return ParsedModifierCollection(modifiers: [])
    }

    private static func makeOversizedResult(input: String, byteCount: Int) -> ParsedModifierCollection {
        let issue = ModifierResolutionIssue(
            code: "FYRE-MOD-004",
            name: "style",
            rawSyntax: String(input.prefix(80)),
            message: "Modifier style string exceeds maximum length of \(maxInputBytes) bytes (\(byteCount) bytes) — rejected.",
            hint: "Reduce the style attribute size below \(maxInputBytes) bytes."
        )
        modifierLogger.warning("\(issue.message, privacy: .public)")
        return ParsedModifierCollection(modifiers: [], parseIssues: [issue])
    }

    private static func parseUncached(
        _ input: String,
        registry: FyreElementRegistry
    ) -> ParsedModifierCollection {
        let signpost = FyreSignposts.beginInterval("ModifierParse")
        defer { FyreSignposts.endInterval("ModifierParse", signpost) }

        let byteCount = input.utf8.count
        if byteCount > maxInputBytes {
            return makeOversizedResult(input: input, byteCount: byteCount)
        }

        let parsed = ModifierSyntaxParser.parseChains(from: input, maxModifiers: maxModifiersPerStyle)

        var parseIssues = parsed.issues
        if parsed.wasTruncated {
            let issue = ModifierResolutionIssue(
                code: "FYRE-MOD-004",
                name: "style",
                rawSyntax: String(input.prefix(80)),
                message: "Modifier style string exceeded maximum of \(maxModifiersPerStyle) modifiers — truncated.",
                hint: "Limit chained modifiers in a single style attribute to at most \(maxModifiersPerStyle)."
            )
            if parseIssues.count < ModifierSyntaxParser.maxParseIssues {
                parseIssues.append(issue)
            } else if !parseIssues.isEmpty {
                parseIssues[parseIssues.count - 1] = issue
            }
        }

        for issue in parseIssues {
            modifierLogger.warning("\(issue.message, privacy: .public)")
        }

        let modifiers = parsed.calls.map {
            ParsedModifier($0, registry: registry)
        }
        return ParsedModifierCollection(modifiers: modifiers, parseIssues: parseIssues)
    }

    private static func parseUncached(
        _ input: String,
        resolvingAttributesOf node: FyreNode,
        registry: FyreElementRegistry
    ) -> ParsedModifierCollection {
        let signpost = FyreSignposts.beginInterval("ModifierParse")
        defer { FyreSignposts.endInterval("ModifierParse", signpost) }

        let byteCount = input.utf8.count
        if byteCount > maxInputBytes {
            return makeOversizedResult(input: input, byteCount: byteCount)
        }

        let parsed = ModifierSyntaxParser.parseChains(from: input, maxModifiers: maxModifiersPerStyle)

        var parseIssues = parsed.issues
        if parsed.wasTruncated {
            let issue = ModifierResolutionIssue(
                code: "FYRE-MOD-004",
                name: "style",
                rawSyntax: String(input.prefix(80)),
                message: "Modifier style string exceeded maximum of \(maxModifiersPerStyle) modifiers — truncated.",
                hint: "Limit chained modifiers in a single style attribute to at most \(maxModifiersPerStyle)."
            )
            if parseIssues.count < ModifierSyntaxParser.maxParseIssues {
                parseIssues.append(issue)
            } else if !parseIssues.isEmpty {
                parseIssues[parseIssues.count - 1] = issue
            }
        }

        var modifiers: [ParsedModifier] = []
        modifiers.reserveCapacity(parsed.calls.count)
        for call in parsed.calls {
            modifiers.append(
                resolveModifierCall(
                    call,
                    on: node,
                    registry: registry,
                    issues: &parseIssues
                )
            )
        }

        for issue in parseIssues {
            modifierLogger.warning("\(issue.message, privacy: .public)")
        }

        return ParsedModifierCollection(modifiers: modifiers, parseIssues: parseIssues)
    }

    private static func resolveModifierCall(
        _ call: ModifierCall,
        on node: FyreNode,
        registry: FyreElementRegistry,
        issues: inout [ModifierResolutionIssue]
    ) -> ParsedModifier {
        var pass1Issues: [ModifierResolutionIssue] = []
        let pass1Call = substituteCall(
            call,
            keepingRawArgIndices: [],
            on: node,
            issues: &pass1Issues
        )
        let pass1Modifier = ParsedModifier(pass1Call, registry: registry, logIssues: false)
        if pass1Modifier.didResolve {
            appendBoundedIssues(pass1Issues, into: &issues)
            return pass1Modifier
        }

        // Legacy two-way binding compatibility (e.g. `sheet(isPresented: attr(showSheet), content: :sheet)`,
        // `alert(attr(alertTitle), isPresented: attr(showAlert), actions: :actions)`):
        // retry keeping top-level untyped `.attr(...)` arguments intact so `NodeBinding(syntax:)` binds
        // reactively while still substituting all other `.attr(...)` arguments.
        if registry.hasAnyModifier(named: call.name) {
            let bindingCandidateIndices = call.arguments.indices.filter { idx in
                if case .attr(_, typeHint: nil, _) = call.arguments[idx].expression {
                    return true
                }
                return false
            }

            if !bindingCandidateIndices.isEmpty {
                let subsets = nonEmptySubsets(of: bindingCandidateIndices)
                for keepRawIndices in subsets {
                    var attemptIssues: [ModifierResolutionIssue] = []
                    let candidateCall = substituteCall(
                        call,
                        keepingRawArgIndices: keepRawIndices,
                        on: node,
                        issues: &attemptIssues
                    )
                    let candidateModifier = ParsedModifier(candidateCall, registry: registry, logIssues: false)
                    if candidateModifier.didResolve {
                        appendBoundedIssues(attemptIssues, into: &issues)
                        return candidateModifier
                    }
                }
            }
        }

        appendBoundedIssues(pass1Issues, into: &issues)
        if let issue = pass1Modifier.issue {
            modifierLogger.warning("\(issue.message, privacy: .public)")
        }
        return pass1Modifier
    }

    private static func nonEmptySubsets(of indices: [Int]) -> [Set<Int>] {
        guard !indices.isEmpty else { return [] }
        guard indices.count <= 4 else {
            return [Set(indices)]
        }

        var result: [Set<Int>] = []
        let count = indices.count
        let totalMasks = 1 << count
        for targetSize in 1...count {
            for mask in 1..<totalMasks where mask.nonzeroBitCount == targetSize {
                var subset: Set<Int> = []
                subset.reserveCapacity(targetSize)
                for bit in 0..<count where (mask & (1 << bit)) != 0 {
                    subset.insert(indices[bit])
                }
                result.append(subset)
            }
        }
        return result
    }

    private static func appendBoundedIssues(
        _ source: [ModifierResolutionIssue],
        into destination: inout [ModifierResolutionIssue]
    ) {
        for issue in source where destination.count < ModifierSyntaxParser.maxParseIssues {
            destination.append(issue)
        }
    }

    private static func substituteCall(
        _ call: ModifierCall,
        keepingRawArgIndices: Set<Int>,
        on node: FyreNode,
        issues: inout [ModifierResolutionIssue]
    ) -> ModifierCall {
        let resolvedCallee = resolveExpr(call.callee, on: node, issues: &issues, depth: 0)
        var resolvedArgs: [ModifierArgument] = []
        resolvedArgs.reserveCapacity(call.arguments.count)
        for (index, arg) in call.arguments.enumerated() {
            if keepingRawArgIndices.contains(index) {
                resolvedArgs.append(arg)
            } else {
                resolvedArgs.append(
                    ModifierArgument(
                        label: arg.label,
                        expression: resolveExpr(arg.expression, on: node, issues: &issues, depth: 0)
                    )
                )
            }
        }
        return ModifierCall(callee: resolvedCallee, arguments: resolvedArgs, rawSource: call.rawSource)
    }

    private static func resolveExpr(
        _ expr: ModifierExpr,
        on node: FyreNode,
        issues: inout [ModifierResolutionIssue],
        depth: Int
    ) -> ModifierExpr {
        guard depth < ModifierSyntaxParser.maxNestingDepth else {
            return expr
        }

        switch expr {
        case .attr(let name, let typeHint, let fallback):
            // Reading `node.attributes[name]` on `@MainActor` establishes `@Observable` tracking
            // so views re-render reactively when referenced attributes mutate.
            if let rawValue = node.attributes[name] {
                if let converted = convertAttributeValue(rawValue, typeHint: typeHint) {
                    return converted
                }
                if let fallback {
                    return resolveExpr(fallback, on: node, issues: &issues, depth: depth + 1)
                }
                if issues.count < ModifierSyntaxParser.maxParseIssues {
                    let expectedType = typeHint?.rawValue ?? "value"
                    issues.append(ModifierResolutionIssue(
                        code: "FYRE-MOD-002",
                        name: "attr",
                        rawSyntax: expr.boundedDescription(),
                        message: "Invalid value '\(rawValue)' for attribute '\(name)' on <\(node.tagName)> in \(expr.boundedDescription()) (expected <\(expectedType)>).",
                        hint: "Provide a valid <\(expectedType)> value for '\(name)' or specify a fallback in attr(\(name), <fallback>)."
                    ))
                }
                return .nil
            } else if let fallback {
                return resolveExpr(fallback, on: node, issues: &issues, depth: depth + 1)
            } else {
                if issues.count < ModifierSyntaxParser.maxParseIssues {
                    issues.append(ModifierResolutionIssue(
                        code: "FYRE-MOD-002",
                        name: "attr",
                        rawSyntax: expr.boundedDescription(),
                        message: "Attribute '\(name)' not found on <\(node.tagName)> for attr(\(name)).",
                        hint: "Set attribute '\(name)' on <\(node.tagName)> or provide a fallback in attr(\(name), <fallback>)."
                    ))
                }
                return .nil
            }

        case .member(let base, let name):
            guard let base else { return expr }
            return .member(
                base: resolveExpr(base, on: node, issues: &issues, depth: depth + 1),
                name: name
            )

        case .call(let call):
            let resolvedCallee = resolveExpr(call.callee, on: node, issues: &issues, depth: depth + 1)
            let resolvedArgs = call.arguments.map { arg in
                ModifierArgument(
                    label: arg.label,
                    expression: resolveExpr(arg.expression, on: node, issues: &issues, depth: depth + 1)
                )
            }
            return .call(ModifierCall(callee: resolvedCallee, arguments: resolvedArgs, rawSource: call.rawSource))

        case .prefix(let op, let operand):
            return .prefix(
                op: op,
                operand: resolveExpr(operand, on: node, issues: &issues, depth: depth + 1)
            )

        case .postfix(let operand, let op):
            return .postfix(
                operand: resolveExpr(operand, on: node, issues: &issues, depth: depth + 1),
                op: op
            )

        case .infix(let lhs, let op, let rhs):
            return .infix(
                lhs: resolveExpr(lhs, on: node, issues: &issues, depth: depth + 1),
                op: op,
                rhs: resolveExpr(rhs, on: node, issues: &issues, depth: depth + 1)
            )

        case .array(let elements):
            return .array(
                elements.map { resolveExpr($0, on: node, issues: &issues, depth: depth + 1) }
            )

        case .tuple(let elements):
            return .tuple(
                elements.map { arg in
                    ModifierArgument(
                        label: arg.label,
                        expression: resolveExpr(arg.expression, on: node, issues: &issues, depth: depth + 1)
                    )
                }
            )

        case .identifier, .integer, .float, .string, .interpolatedString,
             .bool, .nil, .keyPath, .slot, .cssColor, .angleDegrees:
            return expr
        }
    }

    private static func convertAttributeValue(
        _ rawValue: String,
        typeHint: ModifierAttrType?
    ) -> ModifierExpr? {
        switch typeHint {
        case .string, .url:
            return .string(rawValue)

        case .boolean:
            switch rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1":
                return .bool(true)
            case "false", "0":
                return .bool(false)
            default:
                return nil
            }

        case .integer:
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let intValue = Int(trimmed) else {
                return nil
            }
            return .integer(intValue)

        case .number:
            guard let doubleValue = FyreNumberParsing.parseDouble(rawValue) else {
                return nil
            }
            return .float(doubleValue)

        case .length:
            var trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            if lower.hasSuffix("pt") || lower.hasSuffix("px") {
                trimmed = String(trimmed.dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let doubleValue = FyreNumberParsing.parseDouble(trimmed) else {
                return nil
            }
            return .float(doubleValue)

        case .angle:
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.lowercased().hasSuffix("deg") {
                let numPart = String(trimmed.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let deg = FyreNumberParsing.parseDouble(numPart) else {
                    return nil
                }
                return .angleDegrees(deg, raw: trimmed)
            }
            if trimmed.hasPrefix(".") || trimmed.hasPrefix("Angle") {
                return ModifierSyntaxParser.parseExpression(trimmed)
            }
            if let deg = FyreNumberParsing.parseDouble(trimmed) {
                return .angleDegrees(deg, raw: "\(trimmed)deg")
            }
            return nil

        case .color:
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.hasPrefix("#") {
                guard FyreCSSColor.parseHex(String(trimmed.dropFirst())) != nil else {
                    return nil
                }
                return .cssColor(trimmed)
            }
            let lower = trimmed.lowercased()
            if lower.hasPrefix("rgb(")
                || lower.hasPrefix("rgba(")
                || lower.hasPrefix("hsl(")
                || lower.hasPrefix("hsla(")
                || trimmed.hasPrefix(".")
                || trimmed.hasPrefix("Color")
            {
                return ModifierSyntaxParser.parseExpression(trimmed)
            }
            return .member(name: trimmed)

        case nil:
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            switch trimmed {
            case "true":
                return .bool(true)
            case "false":
                return .bool(false)
            default:
                break
            }
            if !trimmed.isEmpty, let intValue = Int(trimmed) {
                return .integer(intValue)
            }
            if let doubleValue = FyreNumberParsing.parseDouble(trimmed) {
                return .float(doubleValue)
            }
            if trimmed.hasPrefix("#"), FyreCSSColor.parseHex(String(trimmed.dropFirst())) != nil {
                return .cssColor(trimmed)
            }
            if trimmed.hasPrefix("."), let parsed = ModifierSyntaxParser.parseExpression(trimmed) {
                return parsed
            }
            return .string(rawValue)
        }
    }

    /// Doubly-linked O(1) LRU cache for parsed modifier collections.
    ///
    /// Uses `unowned(unsafe)` for back-pointers (`prev`) to avoid ARC weak side-table
    /// allocations. All list mutations (`insertAtFront`, `remove`, `removeAll`) clear
    /// `prev`/`next` before releasing strong ownership in `storage`.
    private final class LRUCache {
        private final class Entry {
            let key: String
            var value: ParsedModifierCollection
            unowned(unsafe) var prev: Entry?
            var next: Entry?

            init(key: String, value: ParsedModifierCollection) {
                self.key = key
                self.value = value
            }
        }

        private let capacity: Int
        private var storage: [String: Entry] = [:]
        private var head: Entry?
        private var tail: Entry?

        var count: Int { storage.count }

        init(capacity: Int) {
            self.capacity = max(1, capacity)
            self.storage.reserveCapacity(self.capacity)
        }

        deinit {
            removeAll()
        }

        func get(_ key: String) -> ParsedModifierCollection? {
            guard let entry = storage[key] else { return nil }
            moveToFront(entry)
            return entry.value
        }

        func set(_ value: ParsedModifierCollection, forKey key: String) {
            if let existing = storage[key] {
                existing.value = value
                moveToFront(existing)
                return
            }

            let entry = Entry(key: key, value: value)
            storage[key] = entry
            insertAtFront(entry)

            if storage.count > capacity, let lru = tail {
                remove(lru)
                storage.removeValue(forKey: lru.key)
            }
        }

        func removeAll() {
            var current = head
            head = nil
            tail = nil
            while let entry = current {
                current = entry.next
                entry.next = nil
                entry.prev = nil
            }
            storage.removeAll(keepingCapacity: false)
        }

        private func insertAtFront(_ entry: Entry) {
            entry.prev = nil
            entry.next = head
            head?.prev = entry
            head = entry
            if tail == nil {
                tail = entry
            }
        }

        private func remove(_ entry: Entry) {
            let prev = entry.prev
            let next = entry.next
            if let prev {
                prev.next = next
            } else {
                head = next
            }
            if let next {
                next.prev = prev
            } else {
                tail = prev
            }
            entry.prev = nil
            entry.next = nil
        }

        private func moveToFront(_ entry: Entry) {
            guard head !== entry else { return }
            remove(entry)
            insertAtFront(entry)
        }
    }
}

// MARK: - Modifier Collection (ViewModifier)

public struct ModifierCollection: ViewModifier, Sendable {
    /// Shared empty collection so views can apply `.modifier(parsed?.allAsViewModifiers ?? .empty)`
    /// unconditionally without introducing extra conditional structural branches.
    public nonisolated static let empty = ModifierCollection()

    public var modifiers: [AnyRuntimeViewModifier]

    public nonisolated init(modifiers: [AnyRuntimeViewModifier] = []) {
        self.modifiers = modifiers
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        if modifiers.isEmpty {
            content
        } else {
            applyAll(to: content)
        }
    }

    private func applyAll(to content: Content) -> AnyView {
        var current = modifiers[0].apply(to: content)
        for index in 1..<modifiers.count {
            current = modifiers[index].apply(to: current)
        }
        return current
    }
}

// MARK: - AnyRuntimeViewModifier

public struct AnyRuntimeViewModifier: ViewModifier, @unchecked Sendable {
    let modifier: any RuntimeViewModifier

    public init(_ modifier: any RuntimeViewModifier) {
        self.modifier = modifier
    }

    public init(modifier: any RuntimeViewModifier) {
        self.modifier = modifier
    }

    public func body(content: Content) -> some View {
        apply(to: content)
    }

    /// Opens the existential `RuntimeViewModifier` once and applies it directly
    /// with a single `AnyView` erasure (no redundant outer `ViewModifier` wrapping).
    @MainActor
    func apply<V: View>(to view: V) -> AnyView {
        func open<M: RuntimeViewModifier>(_ concrete: M) -> AnyView {
            AnyView(view.modifier(concrete))
        }
        return open(modifier)
    }
}

public enum AnyRuntimeViewModifierError: Error, LocalizedError {
    case noMatchingRuntimeViewModifier(String)

    public var errorDescription: String? {
        switch self {
        case .noMatchingRuntimeViewModifier(let name):
            return "No matching modifier for '\(name)'"
        }
    }
}

// MARK: - Parsed Modifier

/// Describes why a modifier call in `style="..."` could not be resolved.
public struct ModifierResolutionIssue: Sendable, Equatable {
    /// Maximum length preserved for `rawSyntax` snippets in diagnostics and cached entries.
    public static let maxRawSyntaxLength = 160

    public let code: String
    public let name: String
    public let rawSyntax: String
    public let message: String
    public let hint: String

    public init(
        code: String,
        name: String,
        rawSyntax: String,
        message: String,
        hint: String
    ) {
        self.code = code
        self.name = name
        self.rawSyntax = Self.truncateRawSyntax(rawSyntax)
        self.message = message
        self.hint = hint
    }

    internal static func truncateRawSyntax(_ text: String, maxCharacters: Int = maxRawSyntaxLength) -> String {
        guard maxCharacters > 0 else { return "" }
        guard text.count > maxCharacters else { return text }
        if maxCharacters <= 3 {
            return String(text.prefix(maxCharacters))
        }
        return String(text.prefix(maxCharacters - 3)) + "..."
    }
}

/// A single parsed modifier with all possible context-specific representations.
/// Each view type tries its context-specific version first, then falls back
/// to the generic view modifier.
public struct ParsedModifier: @unchecked Sendable {
    public let name: String
    public let rawSyntax: String
    public let textModifier: AnyRuntimeTextModifier?
    public let imageModifier: AnyRuntimeImageModifier?
    public let shapeModifier: AnyRuntimeShapeModifier?
    public let viewModifier: AnyRuntimeViewModifier?
    public let issue: ModifierResolutionIssue?
    /// Index of the originating pre-split VSS style statement (`0` for single-string styles).
    public let statementIndex: Int

    var didResolve: Bool {
        textModifier != nil || imageModifier != nil || shapeModifier != nil || viewModifier != nil
    }

    @MainActor
    public init(_ node: ModifierCall, registry: FyreElementRegistry, statementIndex: Int = 0) {
        self.init(node, registry: registry, logIssues: true, statementIndex: statementIndex)
    }

    @MainActor
    internal init(
        _ node: ModifierCall,
        registry: FyreElementRegistry,
        logIssues: Bool,
        statementIndex: Int = 0
    ) {
        let modifierName = node.name
        self.name = modifierName
        self.statementIndex = statementIndex
        let rawCallText: String
        if let rawSource = node.rawSource, !rawSource.isEmpty {
            rawCallText = rawSource
        } else {
            rawCallText = node.boundedDescription(maxCharacters: ModifierResolutionIssue.maxRawSyntaxLength)
        }
        let callSnippet = ModifierResolutionIssue.truncateRawSyntax(rawCallText)
        self.rawSyntax = callSnippet

        let textResult = registry.resolveTextModifierWithDiagnostic(named: modifierName, syntax: node)
        let imageResult = registry.resolveImageModifierWithDiagnostic(named: modifierName, syntax: node)
        let shapeResult = registry.resolveShapeModifierWithDiagnostic(named: modifierName, syntax: node)
        let viewResult = registry.resolveViewModifierWithDiagnostic(named: modifierName, syntax: node)

        self.textModifier = textResult.modifier
        self.imageModifier = imageResult.modifier
        self.shapeModifier = shapeResult.modifier
        self.viewModifier = viewResult.modifier

        if textResult.modifier == nil
            && imageResult.modifier == nil
            && shapeResult.modifier == nil
            && viewResult.modifier == nil
            && !modifierName.isEmpty
        {
            let resolvedIssue: ModifierResolutionIssue
            if registry.hasAnyModifier(named: modifierName) {
                let underlyingError = viewResult.lastError
                    ?? textResult.lastError
                    ?? imageResult.lastError
                    ?? shapeResult.lastError
                let reason = underlyingError?.localizedDescription ?? "arguments did not match any supported overload"
                resolvedIssue = ModifierResolutionIssue(
                    code: "FYRE-MOD-002",
                    name: modifierName,
                    rawSyntax: callSnippet,
                    message: "Invalid arguments for modifier '\(callSnippet)': \(reason) — skipped.",
                    hint: "Check the SwiftUI parameter labels and value types for '.\(modifierName)(...)'."
                )
            } else {
                resolvedIssue = ModifierResolutionIssue(
                    code: "FYRE-MOD-001",
                    name: modifierName,
                    rawSyntax: callSnippet,
                    message: "Unsupported or unknown modifier '\(callSnippet)' — skipped.",
                    hint: "Verify spelling, check whether '.\(modifierName)' is available on this OS/platform, or register a custom modifier on FyreElementRegistry."
                )
            }
            self.issue = resolvedIssue
            if logIssues {
                modifierLogger.warning("\(resolvedIssue.message, privacy: .public)")
            }
        } else {
            self.issue = nil
        }
    }

    private init(
        name: String,
        rawSyntax: String,
        textModifier: AnyRuntimeTextModifier?,
        imageModifier: AnyRuntimeImageModifier?,
        shapeModifier: AnyRuntimeShapeModifier?,
        viewModifier: AnyRuntimeViewModifier?,
        issue: ModifierResolutionIssue?,
        statementIndex: Int
    ) {
        self.name = name
        self.rawSyntax = rawSyntax
        self.textModifier = textModifier
        self.imageModifier = imageModifier
        self.shapeModifier = shapeModifier
        self.viewModifier = viewModifier
        self.issue = issue
        self.statementIndex = statementIndex
    }

    internal func withStatementIndex(_ index: Int) -> ParsedModifier {
        guard statementIndex != index else { return self }
        return ParsedModifier(
            name: name,
            rawSyntax: rawSyntax,
            textModifier: textModifier,
            imageModifier: imageModifier,
            shapeModifier: shapeModifier,
            viewModifier: viewModifier,
            issue: issue,
            statementIndex: index
        )
    }
}

// MARK: - Parsed Modifier Collection

/// Collection of parsed modifiers.
///
/// Views with context-specific modifiers iterate through the modifiers,
/// applying their context-specific version until one fails, then apply
/// remaining modifiers as generic view modifiers.
public struct ParsedModifierCollection: @unchecked Sendable {
    public let modifiers: [ParsedModifier]
    /// When `true`, context-specific modifiers (`Text`, `Image`, `Shape`) at the start
    /// of later pre-split VSS statements are partitioned ahead of earlier view-only
    /// statements (VSS 1.0 §11) while strictly preserving intra-statement ordering.
    public let allowsCrossStatementContextPartitioning: Bool
    internal let parseIssues: [ModifierResolutionIssue]
    private let cachedViewModifiers: ModifierCollection

    /// Stored O(1) indicator for whether any modifier or chain-level parse issue was recorded.
    public let hasIssues: Bool

    /// `FYRE-MOD-003` issues for modifiers that only support context-specific elements
    /// (`Text`, `Image`, or `Shape`) and are skipped when applied to a generic `View`.
    public let viewContextDropIssues: [ModifierResolutionIssue]

    public init(
        modifiers: [ParsedModifier],
        parseIssues: [ModifierResolutionIssue] = [],
        allowsCrossStatementContextPartitioning: Bool = false
    ) {
        self.modifiers = modifiers
        self.allowsCrossStatementContextPartitioning = allowsCrossStatementContextPartitioning
        self.parseIssues = parseIssues

        var viewMods: [AnyRuntimeViewModifier] = []
        viewMods.reserveCapacity(modifiers.count)
        var dropIssues: [ModifierResolutionIssue] = []
        var anyModifierIssue = false

        for modifier in modifiers {
            if let viewMod = modifier.viewModifier {
                viewMods.append(viewMod)
            } else if modifier.issue != nil {
                anyModifierIssue = true
            } else if dropIssues.count < ModifierSyntaxParser.maxParseIssues {
                var contexts: [String] = []
                if modifier.textModifier != nil { contexts.append("Text") }
                if modifier.imageModifier != nil { contexts.append("Image") }
                if modifier.shapeModifier != nil { contexts.append("Shape") }
                let contextDesc = contexts.isEmpty ? "context-specific elements" : contexts.joined(separator: "/")
                dropIssues.append(ModifierResolutionIssue(
                    code: "FYRE-MOD-003",
                    name: modifier.name,
                    rawSyntax: modifier.rawSyntax,
                    message: "Modifier '\(modifier.rawSyntax)' is only supported on \(contextDesc) and cannot be applied to a generic View — skipped.",
                    hint: "Use '.\(modifier.name)(...)' on a compatible element type (\(contextDesc))."
                ))
            }
        }

        self.cachedViewModifiers = ModifierCollection(modifiers: viewMods)
        self.viewContextDropIssues = dropIssues
        self.hasIssues = !parseIssues.isEmpty || anyModifierIssue
    }

    /// Structured resolution issues for modifiers that were unknown, invalid, or rejected at parse time.
    public var issues: [ModifierResolutionIssue] {
        guard hasIssues else { return [] }
        if parseIssues.isEmpty {
            return modifiers.compactMap(\.issue)
        }
        return parseIssues + modifiers.compactMap(\.issue)
    }

    /// Names of parsed modifiers that failed to resolve in any modifier domain.
    public var unresolvedModifierNames: [String] {
        issues.map(\.name)
    }

    /// All modifiers that have `RuntimeViewModifier` conformance, precomputed once at parse time.
    /// Used for generic views where all modifiers are applied as `ViewModifier`s.
    ///
    /// Emits deduplicated `FYRE-MOD-003` diagnostics if any context-only (`Text`/`Image`/`Shape`)
    /// modifier was dropped in generic `View` context.
    @MainActor
    public var allAsViewModifiers: ModifierCollection {
        if !viewContextDropIssues.isEmpty {
            for issue in viewContextDropIssues {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: issue.code,
                    message: issue.message,
                    hint: issue.hint,
                    dedupeKey: "mod-view-compat:\(issue.rawSyntax)",
                    deferSessionRecord: true
                )
            }
        }
        return cachedViewModifiers
    }

    // MARK: - Text Application

    /// Applies text-specific modifiers until a view-only modifier is encountered,
    /// then returns the modified `Text` and remaining modifiers as `ViewModifier`s.
    @MainActor
    public func applyToText(
        _ text: SwiftUI.Text,
        fontRegistry: FyreFontRegistry? = nil
    ) -> (text: SwiftUI.Text, viewModifiers: ModifierCollection) {
        let applied = applyToTextWithFontDisplay(text, fontRegistry: fontRegistry)
        return (applied.text, applied.viewModifiers)
    }

    @MainActor
    func applyToTextWithFontDisplay(
        _ text: SwiftUI.Text,
        fontRegistry: FyreFontRegistry? = nil
    ) -> (text: SwiftUI.Text, viewModifiers: ModifierCollection, shouldHideForBlockDisplay: Bool) {
        var result = text
        var remainingViewModifiers: [AnyRuntimeViewModifier] = []
        var shouldHideForBlockDisplay = false

        if !allowsCrossStatementContextPartitioning {
            var barrierReached = false
            for modifier in modifiers {
                applySingleTextModifier(
                    modifier,
                    result: &result,
                    remainingViewModifiers: &remainingViewModifiers,
                    barrierReached: &barrierReached,
                    shouldHideForBlockDisplay: &shouldHideForBlockDisplay,
                    fontRegistry: fontRegistry
                )
            }
            return (result, ModifierCollection(modifiers: remainingViewModifiers), shouldHideForBlockDisplay)
        }

        // VSS 1.0 §11 cross-statement context partitioning:
        // Within each statement (`same statementIndex`), preserve strict barrier ordering.
        // Across statements, lift each later statement's leading direct-text prefix onto
        // `SwiftUI.Text` while preserving relative cascade order among both lifted text
        // modifiers and view modifiers.
        var idx = 0
        let count = modifiers.count
        while idx < count {
            let currentStatement = modifiers[idx].statementIndex
            var statementBarrierReached = false
            while idx < count && modifiers[idx].statementIndex == currentStatement {
                applySingleTextModifier(
                    modifiers[idx],
                    result: &result,
                    remainingViewModifiers: &remainingViewModifiers,
                    barrierReached: &statementBarrierReached,
                    shouldHideForBlockDisplay: &shouldHideForBlockDisplay,
                    fontRegistry: fontRegistry
                )
                idx += 1
            }
        }

        return (result, ModifierCollection(modifiers: remainingViewModifiers), shouldHideForBlockDisplay)
    }

    @MainActor
    private func applySingleTextModifier(
        _ modifier: ParsedModifier,
        result: inout SwiftUI.Text,
        remainingViewModifiers: inout [AnyRuntimeViewModifier],
        barrierReached: inout Bool,
        shouldHideForBlockDisplay: inout Bool,
        fontRegistry: FyreFontRegistry?
    ) {
        if barrierReached {
            if let viewMod = modifier.viewModifier {
                remainingViewModifiers.append(viewMod)
            } else if modifier.textModifier != nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Text-only modifier '\(modifier.rawSyntax)' cannot be applied after a View modifier — skipped.",
                    hint: "Move '.\(modifier.name)(...)' before any generic View modifiers (like .padding or .background) in style=\"...\".",
                    dedupeKey: "mod-text-order:\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            } else if modifier.issue == nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Modifier '\(modifier.rawSyntax)' is not supported on <Text> — skipped.",
                    hint: "This modifier applies only to another element type (such as Image or Shape).",
                    dedupeKey: "mod-text-compat:\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            }
        } else if let textMod = modifier.textModifier, textMod.supportsDirectTextApplication {
            let outcome = textMod.textBody(content: result, fontRegistry: fontRegistry)
            result = outcome.text
            if outcome.shouldHideForBlockDisplay {
                shouldHideForBlockDisplay = true
            }
        } else if let viewMod = modifier.viewModifier {
            barrierReached = true
            remainingViewModifiers.append(viewMod)
        } else if modifier.issue == nil {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .modifier,
                code: "FYRE-MOD-003",
                message: "Modifier '\(modifier.rawSyntax)' is not supported on <Text> — skipped.",
                hint: "This modifier applies only to another element type (such as Image or Shape).",
                dedupeKey: "mod-text-compat:\(modifier.rawSyntax)",
                deferSessionRecord: true
            )
        }
    }

    // MARK: - Image Application

    /// Splits parsed modifiers into leading image-specific modifiers and trailing generic view modifiers,
    /// applying VSS 1.0 §11 cross-statement partitioning when `allowsCrossStatementContextPartitioning` is enabled.
    @MainActor
    internal func splitImageAndViewModifiers(
        node: FyreNode? = nil,
        session: FyreTabSession? = nil,
        elementName: String = "<Image>"
    ) -> (imageModifiers: [AnyRuntimeImageModifier], viewModifiers: ModifierCollection) {
        var imageMods: [AnyRuntimeImageModifier] = []
        var remainingViewModifiers: [AnyRuntimeViewModifier] = []
        let nodePrefix = node.map { "\($0.id):" } ?? ""

        if !allowsCrossStatementContextPartitioning {
            var barrierReached = false
            for modifier in modifiers {
                applySingleImageModifier(
                    modifier,
                    imageMods: &imageMods,
                    remainingViewModifiers: &remainingViewModifiers,
                    barrierReached: &barrierReached,
                    node: node,
                    session: session,
                    elementName: elementName,
                    nodePrefix: nodePrefix
                )
            }
            return (imageMods, ModifierCollection(modifiers: remainingViewModifiers))
        }

        // VSS 1.0 §11 cross-statement context partitioning for Image / AsyncImage.
        var idx = 0
        let count = modifiers.count
        while idx < count {
            let currentStatement = modifiers[idx].statementIndex
            var statementBarrierReached = false
            while idx < count && modifiers[idx].statementIndex == currentStatement {
                applySingleImageModifier(
                    modifiers[idx],
                    imageMods: &imageMods,
                    remainingViewModifiers: &remainingViewModifiers,
                    barrierReached: &statementBarrierReached,
                    node: node,
                    session: session,
                    elementName: elementName,
                    nodePrefix: nodePrefix
                )
                idx += 1
            }
        }

        return (imageMods, ModifierCollection(modifiers: remainingViewModifiers))
    }

    @MainActor
    private func applySingleImageModifier(
        _ modifier: ParsedModifier,
        imageMods: inout [AnyRuntimeImageModifier],
        remainingViewModifiers: inout [AnyRuntimeViewModifier],
        barrierReached: inout Bool,
        node: FyreNode?,
        session: FyreTabSession?,
        elementName: String,
        nodePrefix: String
    ) {
        if barrierReached {
            if let viewMod = modifier.viewModifier {
                remainingViewModifiers.append(viewMod)
            } else if modifier.imageModifier != nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Image-only modifier '\(modifier.rawSyntax)' cannot be applied after a View modifier — skipped.",
                    hint: "Move '.\(modifier.name)(...)' (such as .resizable()) before generic View modifiers like .frame() or .padding().",
                    node: node,
                    session: session,
                    dedupeKey: "mod-image-order:\(nodePrefix)\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            } else if modifier.issue == nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Modifier '\(modifier.rawSyntax)' is not supported on \(elementName) — skipped.",
                    hint: "This modifier applies only to another element type (such as Text or Shape).",
                    node: node,
                    session: session,
                    dedupeKey: "mod-image-compat:\(nodePrefix)\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            }
        } else if let imageMod = modifier.imageModifier {
            imageMods.append(imageMod)
        } else if let viewMod = modifier.viewModifier {
            barrierReached = true
            remainingViewModifiers.append(viewMod)
        } else if modifier.issue == nil {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .modifier,
                code: "FYRE-MOD-003",
                message: "Modifier '\(modifier.rawSyntax)' is not supported on \(elementName) — skipped.",
                hint: "This modifier applies only to another element type (such as Text or Shape).",
                node: node,
                session: session,
                dedupeKey: "mod-image-compat:\(nodePrefix)\(modifier.rawSyntax)",
                deferSessionRecord: true
            )
        }
    }

    /// Applies image-specific modifiers until a view-only modifier is encountered,
    /// then returns the modified `Image` and remaining modifiers as `ViewModifier`s.
    @MainActor
    public func applyToImage(_ image: SwiftUI.Image) -> (image: SwiftUI.Image, viewModifiers: ModifierCollection) {
        let split = splitImageAndViewModifiers()
        let result = split.imageModifiers.reduce(image) { current, imageMod in
            imageMod.imageBody(content: current)
        }
        return (result, split.viewModifiers)
    }

    // MARK: - Shape Application

    /// Applies shape-preserving modifiers (like `trim`) until a view-returning modifier
    /// (like `fill`/`stroke`) or a view-only modifier is encountered, then applies remaining
    /// modifiers via a single `ModifierCollection`.
    @MainActor
    public func applyToShape<S: SwiftUI.Shape>(_ shape: S) -> AnyView {
        var currentShape: any SwiftUI.Shape = shape
        var resultView: AnyView?
        var trailingViewModifiers: [AnyRuntimeViewModifier] = []

        if !allowsCrossStatementContextPartitioning {
            var viewBarrierReached = false
            for modifier in modifiers {
                applySingleShapeModifier(
                    modifier,
                    currentShape: &currentShape,
                    resultView: &resultView,
                    trailingViewModifiers: &trailingViewModifiers,
                    statementViewBarrierReached: &viewBarrierReached
                )
            }
        } else {
            // VSS 1.0 §11 cross-statement context partitioning for Shape:
            // Reset the per-statement view barrier between statements so leading shape
            // modifiers from later statements lift ahead of earlier view-only modifiers,
            // while keeping `resultView != nil` sticky once a terminal `.fill()`/`.stroke()` runs.
            var idx = 0
            let count = modifiers.count
            while idx < count {
                let currentStatement = modifiers[idx].statementIndex
                var statementViewBarrierReached = false
                while idx < count && modifiers[idx].statementIndex == currentStatement {
                    applySingleShapeModifier(
                        modifiers[idx],
                        currentShape: &currentShape,
                        resultView: &resultView,
                        trailingViewModifiers: &trailingViewModifiers,
                        statementViewBarrierReached: &statementViewBarrierReached
                    )
                    idx += 1
                }
            }
        }

        let baseView = resultView ?? AnyView(currentShape)
        if trailingViewModifiers.isEmpty {
            return baseView
        }
        return AnyView(baseView.modifier(ModifierCollection(modifiers: trailingViewModifiers)))
    }

    @MainActor
    private func applySingleShapeModifier(
        _ modifier: ParsedModifier,
        currentShape: inout any SwiftUI.Shape,
        resultView: inout AnyView?,
        trailingViewModifiers: inout [AnyRuntimeViewModifier],
        statementViewBarrierReached: inout Bool
    ) {
        if resultView != nil || statementViewBarrierReached {
            if let viewMod = modifier.viewModifier {
                trailingViewModifiers.append(viewMod)
            } else if modifier.shapeModifier != nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Shape modifier '\(modifier.rawSyntax)' cannot be applied after a view-returning modifier (such as .fill or .stroke) — skipped.",
                    hint: "Move '.\(modifier.name)(...)' before .fill(), .stroke(), or generic View modifiers.",
                    dedupeKey: "mod-shape-order:\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            } else if modifier.issue == nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Modifier '\(modifier.rawSyntax)' is not supported on Shape elements — skipped.",
                    hint: "This modifier applies only to another element type (such as Text or Image).",
                    dedupeKey: "mod-shape-compat:\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            }
        } else if let shapeMod = modifier.shapeModifier {
            let result = shapeMod.shapeBody(content: currentShape)
            switch result {
            case .shape(let newShape):
                currentShape = newShape
            case .view(let view):
                resultView = view
            }
        } else if let viewMod = modifier.viewModifier {
            statementViewBarrierReached = true
            trailingViewModifiers.append(viewMod)
        } else if modifier.issue == nil {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .modifier,
                code: "FYRE-MOD-003",
                message: "Modifier '\(modifier.rawSyntax)' is not supported on Shape elements — skipped.",
                hint: "This modifier applies only to another element type (such as Text or Image).",
                dedupeKey: "mod-shape-compat:\(modifier.rawSyntax)",
                deferSessionRecord: true
            )
        }
    }
}
