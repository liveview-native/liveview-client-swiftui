import Foundation
import os
import SwiftUI
import FyreBridge

/// Runtime registry mapping exact case-sensitive element tag names, SwiftUI
/// modifiers, native functions, and host capabilities.
@MainActor
public final class FyreElementRegistry {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "Registry")
    private static let maxLoggedViewErrors = 256

    public typealias ViewBuilderClosure = @MainActor (FyreNode) -> AnyView
    public typealias ThrowingViewBuilderClosure = @MainActor (FyreNode) throws -> AnyView
    public typealias ViewModifierFactory = @MainActor (ModifierCall) throws -> AnyRuntimeViewModifier
    public typealias TextModifierFactory = @MainActor (ModifierCall) throws -> AnyRuntimeTextModifier
    public typealias ImageModifierFactory = @MainActor (ModifierCall) throws -> AnyRuntimeImageModifier
    public typealias ShapeModifierFactory = @MainActor (ModifierCall) throws -> AnyRuntimeShapeModifier
    public typealias NativeFunctionHandler = @MainActor (FyreTabSession, FyreNode, String?) async -> String?

    /// Result of attempting to render a registered view for a ``FyreNode``.
    public enum ViewRenderResult {
        /// A registered view builder succeeded and produced a view.
        case rendered(AnyView)
        /// A registered view builder threw an error and degraded to a children fallback.
        case failedFallback(AnyView)
        /// No view builder is registered for the node's exact case-sensitive tag name.
        case unknown
    }

    private struct RegisteredFactory<Factory> {
        let typeID: ObjectIdentifier
        let factory: Factory
    }

    private var viewBuilders: [String: ThrowingViewBuilderClosure] = [:]
    private var lowercasedViewTags: [String: String] = [:]
    private var contextSpecificModifierTags: Set<String> = []
    private var viewModifiers: [String: [RegisteredFactory<ViewModifierFactory>]] = [:]
    private var textModifiers: [String: [RegisteredFactory<TextModifierFactory>]] = [:]
    private var imageModifiers: [String: [RegisteredFactory<ImageModifierFactory>]] = [:]
    private var shapeModifiers: [String: [RegisteredFactory<ShapeModifierFactory>]] = [:]
    private var nativeFunctions: [String: NativeFunctionHandler] = [:]
    private var capabilities: [String: any FyreCapabilityProvider] = [:]
    private var loggedViewErrorKeys: Set<String> = []
    private var loggedViewErrorRing: [String] = []
    private var loggedViewErrorCursor: Int = 0

    /// Monotonically incremented whenever any modifier is registered on this registry.
    public private(set) var modifierGeneration: UInt64 = 0

    public init() {}

    // MARK: - View Registration & Lookup

    /// Registers a throwing view builder closure for an exact case-sensitive tag name.
    ///
    /// Any error thrown during view construction is caught centrally by ``renderView(for:onError:)``
    /// so malformed markup or add-on errors degrade gracefully without crashing the app.
    public func registerThrowingView(
        _ tagName: String,
        contextSpecificModifiers: Bool = false,
        builder: @escaping ThrowingViewBuilderClosure
    ) {
        viewBuilders[tagName] = builder
        lowercasedViewTags[tagName.lowercased()] = tagName
        if contextSpecificModifiers {
            contextSpecificModifierTags.insert(tagName)
        } else {
            contextSpecificModifierTags.remove(tagName)
        }
    }

    /// Registers a typed throwing SwiftUI view factory for an exact case-sensitive tag name.
    public func registerThrowingView<V: View>(
        _ tagName: String,
        contextSpecificModifiers: Bool = false,
        _ make: @escaping @MainActor (FyreNode) throws -> V
    ) {
        registerThrowingView(tagName, contextSpecificModifiers: contextSpecificModifiers) { node in
            AnyView(try make(node))
        }
    }

    /// Registers a view builder closure for an exact case-sensitive tag name.
    public func registerView(
        _ tagName: String,
        contextSpecificModifiers: Bool = false,
        builder: @escaping ViewBuilderClosure
    ) {
        registerThrowingView(tagName, contextSpecificModifiers: contextSpecificModifiers) { node in
            builder(node)
        }
    }

    /// Registers a typed SwiftUI view factory for an exact case-sensitive tag name.
    public func registerView<V: View>(
        _ tagName: String,
        contextSpecificModifiers: Bool = false,
        _ make: @escaping @MainActor (FyreNode) -> V
    ) {
        registerView(tagName, contextSpecificModifiers: contextSpecificModifiers) { node in
            AnyView(make(node))
        }
    }

    /// Renders a registered view for `node` using exact case-sensitive tag lookup
    /// inside a central error boundary, distinguishing successful renders from
    /// thrown-builder fallbacks and unregistered tags.
    public func renderViewResult(
        for node: FyreNode,
        onError: (@MainActor (any Error) -> Void)? = nil
    ) -> ViewRenderResult {
        guard let builder = viewBuilders[node.tagName] else {
            return .unknown
        }
        do {
            return .rendered(try builder(node))
        } catch {
            let errorKey = "\(node.instanceID):\(node.tagName):\(error.localizedDescription)"
            if recordLoggedViewErrorKey(errorKey) {
                Self.logger.error(
                    "View builder for '<\(node.tagName, privacy: .public)>' threw: \(error.localizedDescription, privacy: .public); falling back to children"
                )
            }
            onError?(error)
            return .failedFallback(
                AnyView(
                    SwiftUI.Group {
                        node.childrenViews()
                    }
                )
            )
        }
    }

    private func recordLoggedViewErrorKey(_ key: String) -> Bool {
        guard loggedViewErrorKeys.insert(key).inserted else {
            return false
        }
        if loggedViewErrorRing.count < Self.maxLoggedViewErrors {
            loggedViewErrorRing.append(key)
        } else {
            let evicted = loggedViewErrorRing[loggedViewErrorCursor]
            loggedViewErrorKeys.remove(evicted)
            loggedViewErrorRing[loggedViewErrorCursor] = key
            loggedViewErrorCursor = (loggedViewErrorCursor + 1) % Self.maxLoggedViewErrors
        }
        return true
    }

    /// Renders a registered view for `node` using exact case-sensitive tag lookup
    /// inside a central error boundary.
    ///
    /// - Returns: `nil` when `node.tagName` is not registered. When a registered
    ///   builder throws, logs the failure, invokes `onError`, and falls back to
    ///   rendering `node.childrenViews()` with `.disabled(node.isDisabled)` and
    ///   `.environment(node)` so sibling views remain interactive.
    public func renderView(
        for node: FyreNode,
        onError: (@MainActor (any Error) -> Void)? = nil
    ) -> AnyView? {
        switch renderViewResult(for: node, onError: onError) {
        case .rendered(let view):
            return view
        case .failedFallback(let fallbackView):
            return AnyView(
                fallbackView
                    .disabled(node.isDisabled)
                    .environment(node)
            )
        case .unknown:
            return nil
        }
    }

    /// Returns `true` if a view is registered for the exact case-sensitive `tagName`.
    public func hasView(for tagName: String) -> Bool {
        viewBuilders[tagName] != nil
    }

    /// Returns a registered tag name matching `tagName` case-insensitively in O(1), if one exists
    /// with different casing (never suggests an exact-case already-registered tag).
    public func suggestedViewTag(for tagName: String) -> String? {
        guard viewBuilders[tagName] == nil,
              let candidate = lowercasedViewTags[tagName.lowercased()],
              candidate != tagName
        else {
            return nil
        }
        return candidate
    }

    /// Returns `true` if any modifier (view, text, image, or shape) is registered under `name`.
    public func hasAnyModifier(named name: String) -> Bool {
        viewModifiers[name] != nil
            || textModifiers[name] != nil
            || imageModifiers[name] != nil
            || shapeModifiers[name] != nil
    }

    /// Returns `true` if the view for `tagName` applies its own context-specific
    /// modifiers (such as `Text`, `Image`, or `Shape` views).
    public func isContextSpecificModifierView(_ tagName: String) -> Bool {
        contextSpecificModifierTags.contains(tagName)
    }

    // MARK: - Modifier Registration & O(1) Resolution

    /// Registers a generic ``RuntimeViewModifier`` indexed by its `baseName`.
    public func registerViewModifier<M: RuntimeViewModifier>(_ type: M.Type) {
        let typeID = ObjectIdentifier(type)
        var list = viewModifiers[M.baseName] ?? []
        list.removeAll { $0.typeID == typeID }
        list.append(RegisteredFactory<ViewModifierFactory>(typeID: typeID) { syntax in
            AnyRuntimeViewModifier(try M(syntax: syntax))
        })
        viewModifiers[M.baseName] = list
        modifierGeneration &+= 1
    }

    /// Registers a ``RuntimeTextModifier`` indexed by its `baseName`.
    public func registerTextModifier<M: RuntimeTextModifier>(_ type: M.Type) {
        let typeID = ObjectIdentifier(type)
        var list = textModifiers[M.baseName] ?? []
        list.removeAll { $0.typeID == typeID }
        list.append(RegisteredFactory<TextModifierFactory>(typeID: typeID) { syntax in
            AnyRuntimeTextModifier(try M(syntax: syntax))
        })
        textModifiers[M.baseName] = list
        modifierGeneration &+= 1
    }

    /// Registers a ``RuntimeImageModifier`` indexed by its `baseName`.
    public func registerImageModifier<M: RuntimeImageModifier>(_ type: M.Type) {
        let typeID = ObjectIdentifier(type)
        var list = imageModifiers[M.baseName] ?? []
        list.removeAll { $0.typeID == typeID }
        list.append(RegisteredFactory<ImageModifierFactory>(typeID: typeID) { syntax in
            AnyRuntimeImageModifier(try M(syntax: syntax))
        })
        imageModifiers[M.baseName] = list
        modifierGeneration &+= 1
    }

    /// Registers a ``RuntimeShapeModifier`` indexed by its `baseName`.
    public func registerShapeModifier<M: RuntimeShapeModifier>(_ type: M.Type) {
        let typeID = ObjectIdentifier(type)
        var list = shapeModifiers[M.baseName] ?? []
        list.removeAll { $0.typeID == typeID }
        list.append(RegisteredFactory<ShapeModifierFactory>(typeID: typeID) { syntax in
            AnyRuntimeShapeModifier(try M(syntax: syntax))
        })
        shapeModifiers[M.baseName] = list
        modifierGeneration &+= 1
    }

    /// Resolves a view modifier in O(1) by its `baseName`, preferring later registrations
    /// so custom overrides take precedence over built-ins.
    public func resolveViewModifier(
        named name: String,
        syntax: ModifierCall
    ) -> AnyRuntimeViewModifier? {
        resolveViewModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves a view modifier in O(1) and returns the highest-precedence parse error when registered factories reject `syntax`.
    public func resolveViewModifierWithDiagnostic(
        named name: String,
        syntax: ModifierCall
    ) -> (modifier: AnyRuntimeViewModifier?, lastError: (any Error)?) {
        guard let factories = viewModifiers[name] else { return (nil, nil) }
        var primaryError: (any Error)?
        for entry in factories.reversed() {
            do {
                return (try entry.factory(syntax), nil)
            } catch {
                if primaryError == nil {
                    primaryError = error
                }
            }
        }
        return (nil, primaryError)
    }

    /// Resolves a text modifier in O(1) by its `baseName`.
    public func resolveTextModifier(
        named name: String,
        syntax: ModifierCall
    ) -> AnyRuntimeTextModifier? {
        resolveTextModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves a text modifier in O(1) and returns the highest-precedence parse error when registered factories reject `syntax`.
    public func resolveTextModifierWithDiagnostic(
        named name: String,
        syntax: ModifierCall
    ) -> (modifier: AnyRuntimeTextModifier?, lastError: (any Error)?) {
        guard let factories = textModifiers[name] else { return (nil, nil) }
        var primaryError: (any Error)?
        for entry in factories.reversed() {
            do {
                return (try entry.factory(syntax), nil)
            } catch {
                if primaryError == nil {
                    primaryError = error
                }
            }
        }
        return (nil, primaryError)
    }

    /// Resolves an image modifier in O(1) by its `baseName`.
    public func resolveImageModifier(
        named name: String,
        syntax: ModifierCall
    ) -> AnyRuntimeImageModifier? {
        resolveImageModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves an image modifier in O(1) and returns the highest-precedence parse error when registered factories reject `syntax`.
    public func resolveImageModifierWithDiagnostic(
        named name: String,
        syntax: ModifierCall
    ) -> (modifier: AnyRuntimeImageModifier?, lastError: (any Error)?) {
        guard let factories = imageModifiers[name] else { return (nil, nil) }
        var primaryError: (any Error)?
        for entry in factories.reversed() {
            do {
                return (try entry.factory(syntax), nil)
            } catch {
                if primaryError == nil {
                    primaryError = error
                }
            }
        }
        return (nil, primaryError)
    }

    /// Resolves a shape modifier in O(1) by its `baseName`.
    public func resolveShapeModifier(
        named name: String,
        syntax: ModifierCall
    ) -> AnyRuntimeShapeModifier? {
        resolveShapeModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves a shape modifier in O(1) and returns the highest-precedence parse error when registered factories reject `syntax`.
    public func resolveShapeModifierWithDiagnostic(
        named name: String,
        syntax: ModifierCall
    ) -> (modifier: AnyRuntimeShapeModifier?, lastError: (any Error)?) {
        guard let factories = shapeModifiers[name] else { return (nil, nil) }
        var primaryError: (any Error)?
        for entry in factories.reversed() {
            do {
                return (try entry.factory(syntax), nil)
            } catch {
                if primaryError == nil {
                    primaryError = error
                }
            }
        }
        return (nil, primaryError)
    }

    // MARK: - Native Functions

    /// Registers a native function callable from the runtime for a given name.
    public func registerFunction(_ name: String, handler: @escaping NativeFunctionHandler) {
        nativeFunctions[name] = handler
    }

    /// Invokes a registered native function if present.
    public func invokeFunction(
        _ name: String,
        session: FyreTabSession,
        node: FyreNode,
        argumentJSON: String?
    ) async -> String? {
        guard let handler = nativeFunctions[name] else {
            Self.logger.warning("No registered native function named '\(name)'")
            return nil
        }
        return await handler(session, node, argumentJSON)
    }

    // MARK: - Capabilities

    /// Registers a host capability provider keyed by its capability identifier.
    public func registerCapability(_ provider: any FyreCapabilityProvider) {
        capabilities[provider.capabilityID] = provider
    }

    /// Unregisters a previously registered capability provider.
    public func unregisterCapability(id: String) {
        capabilities.removeValue(forKey: id)
    }

    /// Returns the capability provider registered for `id`, if any.
    public func capability(for id: String) -> (any FyreCapabilityProvider)? {
        capabilities[id]
    }

    /// All registered capability providers.
    public var allCapabilities: [any FyreCapabilityProvider] {
        Array(capabilities.values)
    }

    // MARK: - Diagnostics & Dialect Capabilities

    /// Exact case-sensitive set of all registered element tag names.
    public var registeredElementNames: Set<String> {
        Set(viewBuilders.keys)
    }

    /// Exact case-sensitive set of all registered modifier base names across view, text,
    /// image, and shape modifier domains.
    public var registeredModifierNames: Set<String> {
        var names = Set<String>()
        names.reserveCapacity(
            viewModifiers.count + textModifiers.count + imageModifiers.count + shapeModifiers.count
        )
        names.formUnion(viewModifiers.keys)
        names.formUnion(textModifiers.keys)
        names.formUnion(imageModifiers.keys)
        names.formUnion(shapeModifiers.keys)
        return names
    }

    /// Evaluates whether a single modifier call signature (e.g., `"glassEffect()"` or
    /// `"tabViewStyle(.sidebarAdaptable)"`) is supported by this registry.
    public func supportsModifierSignature(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let parsed = ModifierSyntaxParser.parseChains(from: trimmed, maxModifiers: 1)
        guard parsed.issues.isEmpty, !parsed.wasTruncated, parsed.calls.count == 1 else {
            return false
        }
        let call = parsed.calls[0]
        if call.arguments.isEmpty && hasAnyModifier(named: call.name) {
            return true
        }
        guard ParsedModifier(call, registry: self, logIssues: false).didResolve else {
            return false
        }
        return Self.isModifierSignatureAvailableOnCurrentPlatform(call)
    }

    /// Builds a sendable ``FyreDialectCapabilities`` manifest reflecting this registry's
    /// registered elements, modifiers, and a deadlock-free signature probe closure for
    /// VSS 1.0 `@supports (...)` evaluation (§9.3).
    public func makeDialectCapabilities() -> FyreDialectCapabilities {
        let elements = registeredElementNames
        let modifiers = registeredModifierNames
        return FyreDialectCapabilities(
            dialect: "swiftui",
            supportedElements: elements,
            supportedModifiers: modifiers,
            supportsModifierSignature: { [weak self] query in
                if Thread.isMainThread {
                    return MainActor.assumeIsolated {
                        if let self {
                            return self.supportsModifierSignature(query)
                        }
                        return Self.evaluateOffMainModifierSignature(query, supportedModifiers: modifiers)
                    }
                }
                return Self.evaluateOffMainModifierSignature(query, supportedModifiers: modifiers)
            }
        )
    }

    private nonisolated static func evaluateOffMainModifierSignature(
        _ query: String,
        supportedModifiers: Set<String>
    ) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let parsed = ModifierSyntaxParser.parseChains(from: trimmed, maxModifiers: 1)
        guard parsed.issues.isEmpty, !parsed.wasTruncated, parsed.calls.count == 1 else {
            return false
        }
        let call = parsed.calls[0]
        guard supportedModifiers.contains(call.name) else {
            return false
        }
        if call.arguments.isEmpty {
            return true
        }
        switch call.name {
        case "tabViewStyle":
            guard call.arguments.count == 1,
                  call.arguments[0].label == nil,
                  let tabStyle = AnyTabViewStyle(syntax: call.arguments[0].expression)
            else {
                return false
            }
            return isTabViewStyleAvailableOnCurrentPlatform(tabStyle)
        case "glassEffect":
            guard call.arguments.count <= 2 else { return false }
            var unlabeledCount = 0
            var seenInLabel = false
            for arg in call.arguments {
                if let label = arg.label {
                    guard label == "in", !seenInLabel else { return false }
                    seenInLabel = true
                } else {
                    guard unlabeledCount == 0 else { return false }
                    unlabeledCount += 1
                    guard GlassEffectModifier.Spec(syntax: arg.expression) != nil else {
                        return false
                    }
                }
            }
            return true
        default:
            return isModifierSignatureAvailableOnCurrentPlatform(call)
        }
    }

    private nonisolated static func isModifierSignatureAvailableOnCurrentPlatform(
        _ call: ModifierCall
    ) -> Bool {
        if call.name == "tabViewStyle",
           call.arguments.count == 1,
           call.arguments[0].label == nil,
           let tabStyle = AnyTabViewStyle(syntax: call.arguments[0].expression)
        {
            return isTabViewStyleAvailableOnCurrentPlatform(tabStyle)
        }
        return true
    }

    private nonisolated static func isTabViewStyleAvailableOnCurrentPlatform(
        _ tabStyle: AnyTabViewStyle
    ) -> Bool {
        switch tabStyle.style {
        case .sidebarAdaptable, .tabBarOnly:
            #if os(watchOS)
            return false
            #else
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, *) {
                return true
            } else {
                return false
            }
            #endif
        case .automatic, .page, .verticalPage, .grouped:
            return true
        }
    }

    /// Total number of registered view tags.
    public var registeredViewCount: Int {
        viewBuilders.count
    }

    /// Total number of distinct registered view modifier base names.
    public var registeredViewModifierNamesCount: Int {
        viewModifiers.count
    }

    // MARK: - Standard Registry

    /// Creates a registry populated with all built-in SwiftUI views and modifiers.
    public static func standard() -> FyreElementRegistry {
        let registry = FyreElementRegistry()
        registry.registerBuiltInControlTextImageViews()
        registry.registerBuiltInContainerNavShapeViews()
        registry.registerBuiltInModifiers()
        return registry
    }
}
