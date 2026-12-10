import Foundation
import Observation
import os
import SwiftParser
import SwiftSyntax
import SwiftUI

private let modifierLogger = Logger(subsystem: "dev.fyre.swiftui", category: "modifiers")

/// Parses SwiftUI modifier syntax strings into typed modifier collections using
/// O(1) lookups against a ``FyreElementRegistry``, backed by a bounded LRU cache.
@Observable
@MainActor
public final class ModifierParser {
    /// Default maximum number of cached modifier strings.
    public static let maxCacheEntries = 512

    private let registry: FyreElementRegistry

    @ObservationIgnored
    private var cache: LRUCache

    private static var defaultStaticRegistry: FyreElementRegistry?

    public init(registry: FyreElementRegistry, maxCacheEntries: Int = ModifierParser.maxCacheEntries) {
        self.registry = registry
        self.cache = LRUCache(capacity: max(1, maxCacheEntries))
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
    /// Note: This does not use the instance cache.
    public static func parseStatic(
        _ input: String,
        registry: FyreElementRegistry? = nil
    ) -> ParsedModifierCollection {
        let resolvedRegistry: FyreElementRegistry
        if let registry {
            resolvedRegistry = registry
        } else if let existing = defaultStaticRegistry {
            resolvedRegistry = existing
        } else {
            let standard = FyreElementRegistry.standard()
            defaultStaticRegistry = standard
            resolvedRegistry = standard
        }
        return parseUncached(input, registry: resolvedRegistry)
    }

    /// Parses an input modifier syntax string into a collection of modifiers,
    /// returning a cached result when available.
    public func parse(_ input: String) -> ParsedModifierCollection {
        if let cached = cache.get(input) {
            return cached
        }
        let result = Self.parseUncached(input, registry: registry)
        cache.set(result, forKey: input)
        return result
    }

    private static func parseUncached(
        _ input: String,
        registry: FyreElementRegistry
    ) -> ParsedModifierCollection {
        let syntax = Parser.parse(source: input)
        let collector = FunctionCallCollector(viewMode: .fixedUp)
        collector.walk(syntax)

        let modifiers = collector.functionCalls.map {
            ParsedModifier($0, registry: registry)
        }
        return ParsedModifierCollection(modifiers: modifiers)
    }

    /// Collects function call syntax nodes in order (parent before child in chains).
    final class FunctionCallCollector: SyntaxVisitor {
        var functionCalls: [FunctionCallExprSyntax] = []

        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            if let parentModifier = node.calledExpression
                .as(MemberAccessExprSyntax.self)?
                .base?
                .as(FunctionCallExprSyntax.self)
            {
                _ = visit(parentModifier)
            }
            functionCalls.append(node)
            return .skipChildren
        }
    }

    /// Doubly-linked O(1) LRU cache for parsed modifier collections.
    private final class LRUCache {
        private final class Entry {
            let key: String
            var value: ParsedModifierCollection
            var prev: Entry?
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
            storage.removeAll(keepingCapacity: false)
            head = nil
            tail = nil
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

public struct ModifierCollection: ViewModifier {
    public var modifiers: [AnyRuntimeViewModifier]

    public init(modifiers: [AnyRuntimeViewModifier] = []) {
        self.modifiers = modifiers
    }

    public func body(content: Content) -> some View {
        modifiers.reduce(AnyView(content)) { view, modifier in
            AnyView(view.modifier(modifier))
        }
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
        AnyView(_unwrap(content: content, modifier: modifier))
    }

    private func _unwrap(content: Content, modifier: some ViewModifier) -> some View {
        content.modifier(modifier)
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
        self.rawSyntax = rawSyntax
        self.message = message
        self.hint = hint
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

    @MainActor
    public init(_ node: FunctionCallExprSyntax, registry: FyreElementRegistry) {
        let modifierName: String
        if let name = node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text {
            modifierName = name
        } else if let name = node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text {
            modifierName = name
        } else {
            modifierName = ""
        }
        self.name = modifierName
        let callSnippet = "\(modifierName)(\(node.arguments.trimmedDescription))"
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
            modifierLogger.warning("\(resolvedIssue.message, privacy: .public)")
        } else {
            self.issue = nil
        }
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

    public init(modifiers: [ParsedModifier]) {
        self.modifiers = modifiers
    }

    /// Structured resolution issues for modifiers that were unknown or had invalid arguments.
    public var issues: [ModifierResolutionIssue] {
        modifiers.compactMap(\.issue)
    }

    /// Names of parsed modifiers that failed to resolve in any modifier domain.
    public var unresolvedModifierNames: [String] {
        issues.map(\.name)
    }

    /// All modifiers that have `RuntimeViewModifier` conformance.
    /// Used for generic views where all modifiers are applied as `ViewModifier`s.
    @MainActor
    public var allAsViewModifiers: ModifierCollection {
        ModifierCollection(modifiers: modifiers.compactMap(\.viewModifier))
    }

    // MARK: - Text Application

    /// Applies text-specific modifiers until one fails (no text version),
    /// then returns the modified `Text` and remaining modifiers as `ViewModifier`s.
    @MainActor
    public func applyToText(_ text: SwiftUI.Text) -> (text: SwiftUI.Text, viewModifiers: ModifierCollection) {
        var result = text
        var remainingViewModifiers: [AnyRuntimeViewModifier] = []
        var barrierReached = false

        for modifier in modifiers {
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
                        dedupeKey: "mod-text-order:\(modifier.rawSyntax)"
                    )
                }
            } else if let textMod = modifier.textModifier {
                result = textMod.textBody(content: result)
            } else {
                barrierReached = true
                if let viewMod = modifier.viewModifier {
                    remainingViewModifiers.append(viewMod)
                } else if modifier.issue == nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Modifier '\(modifier.rawSyntax)' is not supported on <Text> — skipped.",
                        hint: "This modifier applies only to another element type (such as Image or Shape).",
                        dedupeKey: "mod-text-compat:\(modifier.rawSyntax)"
                    )
                }
            }
        }

        return (result, ModifierCollection(modifiers: remainingViewModifiers))
    }

    // MARK: - Image Application

    /// Applies image-specific modifiers until one fails (no image version),
    /// then returns the modified `Image` and remaining modifiers as `ViewModifier`s.
    @MainActor
    public func applyToImage(_ image: SwiftUI.Image) -> (image: SwiftUI.Image, viewModifiers: ModifierCollection) {
        var result = image
        var remainingViewModifiers: [AnyRuntimeViewModifier] = []
        var barrierReached = false

        for modifier in modifiers {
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
                        dedupeKey: "mod-image-order:\(modifier.rawSyntax)"
                    )
                }
            } else if let imageMod = modifier.imageModifier {
                result = imageMod.imageBody(content: result)
            } else {
                barrierReached = true
                if let viewMod = modifier.viewModifier {
                    remainingViewModifiers.append(viewMod)
                } else if modifier.issue == nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Modifier '\(modifier.rawSyntax)' is not supported on <Image> — skipped.",
                        hint: "This modifier applies only to another element type (such as Text or Shape).",
                        dedupeKey: "mod-image-compat:\(modifier.rawSyntax)"
                    )
                }
            }
        }

        return (result, ModifierCollection(modifiers: remainingViewModifiers))
    }

    // MARK: - Shape Application

    /// Applies shape-preserving modifiers (like `trim`) until a view-returning modifier
    /// (like `fill`/`stroke`) or a view-only modifier is encountered, then applies remaining
    /// modifiers as `ViewModifier`s.
    @MainActor
    public func applyToShape<S: SwiftUI.Shape>(_ shape: S) -> AnyView {
        var currentShape: any SwiftUI.Shape = shape
        var resultView: AnyView?

        for modifier in modifiers {
            if let currentView = resultView {
                if let viewMod = modifier.viewModifier {
                    resultView = AnyView(currentView.modifier(viewMod))
                } else if modifier.shapeModifier != nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Shape modifier '\(modifier.rawSyntax)' cannot be applied after a view-returning modifier (such as .fill or .stroke) — skipped.",
                        hint: "Move '.\(modifier.name)(...)' before .fill(), .stroke(), or generic View modifiers.",
                        dedupeKey: "mod-shape-order:\(modifier.rawSyntax)"
                    )
                } else if modifier.issue == nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Modifier '\(modifier.rawSyntax)' is not supported on Shape elements — skipped.",
                        hint: "This modifier applies only to another element type (such as Text or Image).",
                        dedupeKey: "mod-shape-compat:\(modifier.rawSyntax)"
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
                resultView = AnyView(AnyView(currentShape).modifier(viewMod))
            } else if modifier.issue == nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Modifier '\(modifier.rawSyntax)' is not supported on Shape elements — skipped.",
                    hint: "This modifier applies only to another element type (such as Text or Image).",
                    dedupeKey: "mod-shape-compat:\(modifier.rawSyntax)"
                )
            }
        }

        return resultView ?? AnyView(currentShape)
    }
}
