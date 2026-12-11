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

    @MainActor
    public init(_ node: ModifierCall, registry: FyreElementRegistry) {
        let modifierName = node.name
        self.name = modifierName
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
    private let parseIssues: [ModifierResolutionIssue]
    private let cachedViewModifiers: ModifierCollection

    /// Stored O(1) indicator for whether any modifier or chain-level parse issue was recorded.
    public let hasIssues: Bool

    /// `FYRE-MOD-003` issues for modifiers that only support context-specific elements
    /// (`Text`, `Image`, or `Shape`) and are skipped when applied to a generic `View`.
    public let viewContextDropIssues: [ModifierResolutionIssue]

    public init(modifiers: [ParsedModifier], parseIssues: [ModifierResolutionIssue] = []) {
        self.modifiers = modifiers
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
        var barrierReached = false
        var shouldHideForBlockDisplay = false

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

        return (result, ModifierCollection(modifiers: remainingViewModifiers), shouldHideForBlockDisplay)
    }

    // MARK: - Image Application

    /// Applies image-specific modifiers until a view-only modifier is encountered,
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
                        dedupeKey: "mod-image-order:\(modifier.rawSyntax)",
                        deferSessionRecord: true
                    )
                } else if modifier.issue == nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Modifier '\(modifier.rawSyntax)' is not supported on <Image> — skipped.",
                        hint: "This modifier applies only to another element type (such as Text or Shape).",
                        dedupeKey: "mod-image-compat:\(modifier.rawSyntax)",
                        deferSessionRecord: true
                    )
                }
            } else if let imageMod = modifier.imageModifier {
                result = imageMod.imageBody(content: result)
            } else if let viewMod = modifier.viewModifier {
                barrierReached = true
                remainingViewModifiers.append(viewMod)
            } else if modifier.issue == nil {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .modifier,
                    code: "FYRE-MOD-003",
                    message: "Modifier '\(modifier.rawSyntax)' is not supported on <Image> — skipped.",
                    hint: "This modifier applies only to another element type (such as Text or Shape).",
                    dedupeKey: "mod-image-compat:\(modifier.rawSyntax)",
                    deferSessionRecord: true
                )
            }
        }

        return (result, ModifierCollection(modifiers: remainingViewModifiers))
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

        for modifier in modifiers {
            if resultView != nil || !trailingViewModifiers.isEmpty {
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

        let baseView = resultView ?? AnyView(currentShape)
        if trailingViewModifiers.isEmpty {
            return baseView
        }
        return AnyView(baseView.modifier(ModifierCollection(modifiers: trailingViewModifiers)))
    }
}
