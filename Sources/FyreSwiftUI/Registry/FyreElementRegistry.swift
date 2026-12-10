import Foundation
import os
import SwiftSyntax
import SwiftUI
import FyreBridge

/// Runtime registry mapping exact case-sensitive element tag names, SwiftUI
/// modifiers, native functions, and host capabilities.
@MainActor
public final class FyreElementRegistry {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "Registry")

    public typealias ViewBuilderClosure = @MainActor (FyreNode) -> AnyView
    public typealias ThrowingViewBuilderClosure = @MainActor (FyreNode) throws -> AnyView
    public typealias ViewModifierFactory = @MainActor (FunctionCallExprSyntax) throws -> AnyRuntimeViewModifier
    public typealias TextModifierFactory = @MainActor (FunctionCallExprSyntax) throws -> AnyRuntimeTextModifier
    public typealias ImageModifierFactory = @MainActor (FunctionCallExprSyntax) throws -> AnyRuntimeImageModifier
    public typealias ShapeModifierFactory = @MainActor (FunctionCallExprSyntax) throws -> AnyRuntimeShapeModifier
    public typealias NativeFunctionHandler = @MainActor (FyreTabSession, FyreNode, String?) async -> String?

    private var viewBuilders: [String: ThrowingViewBuilderClosure] = [:]
    private var contextSpecificModifierTags: Set<String> = []
    private var viewModifiers: [String: [ViewModifierFactory]] = [:]
    private var textModifiers: [String: [TextModifierFactory]] = [:]
    private var imageModifiers: [String: [ImageModifierFactory]] = [:]
    private var shapeModifiers: [String: [ShapeModifierFactory]] = [:]
    private var nativeFunctions: [String: NativeFunctionHandler] = [:]
    private var capabilities: [String: any FyreCapabilityProvider] = [:]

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
    /// inside a central error boundary.
    ///
    /// - Returns: `nil` when `node.tagName` is not registered. When a registered
    ///   builder throws, logs the failure, invokes `onError`, and falls back to
    ///   rendering `node.childrenViews()` so sibling views remain interactive.
    public func renderView(
        for node: FyreNode,
        onError: (@MainActor (any Error) -> Void)? = nil
    ) -> AnyView? {
        guard let builder = viewBuilders[node.tagName] else {
            return nil
        }
        do {
            return try builder(node)
        } catch {
            Self.logger.error(
                "View builder for '<\(node.tagName, privacy: .public)>' threw: \(error.localizedDescription, privacy: .public); falling back to children"
            )
            onError?(error)
            return AnyView(
                SwiftUI.Group {
                    node.childrenViews()
                }
            )
        }
    }

    /// Returns `true` if a view is registered for the exact case-sensitive `tagName`.
    public func hasView(for tagName: String) -> Bool {
        viewBuilders[tagName] != nil
    }

    /// Returns a registered tag name matching `tagName` case-insensitively, if one exists
    /// (used to surface actionable "Did you mean '<VStack>'?" diagnostics on VML casing typos).
    public func suggestedViewTag(for tagName: String) -> String? {
        let lowercased = tagName.lowercased()
        return viewBuilders.keys.first { $0.lowercased() == lowercased }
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
        viewModifiers[M.baseName, default: []].append { syntax in
            AnyRuntimeViewModifier(try M(syntax: syntax))
        }
    }

    /// Registers a ``RuntimeTextModifier`` indexed by its `baseName`.
    public func registerTextModifier<M: RuntimeTextModifier>(_ type: M.Type) {
        textModifiers[M.baseName, default: []].append { syntax in
            AnyRuntimeTextModifier(try M(syntax: syntax))
        }
    }

    /// Registers a ``RuntimeImageModifier`` indexed by its `baseName`.
    public func registerImageModifier<M: RuntimeImageModifier>(_ type: M.Type) {
        imageModifiers[M.baseName, default: []].append { syntax in
            AnyRuntimeImageModifier(try M(syntax: syntax))
        }
    }

    /// Registers a ``RuntimeShapeModifier`` indexed by its `baseName`.
    public func registerShapeModifier<M: RuntimeShapeModifier>(_ type: M.Type) {
        shapeModifiers[M.baseName, default: []].append { syntax in
            AnyRuntimeShapeModifier(try M(syntax: syntax))
        }
    }

    /// Resolves a view modifier in O(1) by its `baseName`, preferring later registrations
    /// so custom overrides take precedence over built-ins.
    public func resolveViewModifier(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> AnyRuntimeViewModifier? {
        resolveViewModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves a view modifier in O(1) and returns the last parse error when registered factories reject `syntax`.
    public func resolveViewModifierWithDiagnostic(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> (modifier: AnyRuntimeViewModifier?, lastError: (any Error)?) {
        guard let factories = viewModifiers[name] else { return (nil, nil) }
        var lastError: (any Error)?
        for factory in factories.reversed() {
            do {
                return (try factory(syntax), nil)
            } catch {
                lastError = error
            }
        }
        return (nil, lastError)
    }

    /// Resolves a text modifier in O(1) by its `baseName`.
    public func resolveTextModifier(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> AnyRuntimeTextModifier? {
        resolveTextModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves a text modifier in O(1) and returns the last parse error when registered factories reject `syntax`.
    public func resolveTextModifierWithDiagnostic(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> (modifier: AnyRuntimeTextModifier?, lastError: (any Error)?) {
        guard let factories = textModifiers[name] else { return (nil, nil) }
        var lastError: (any Error)?
        for factory in factories.reversed() {
            do {
                return (try factory(syntax), nil)
            } catch {
                lastError = error
            }
        }
        return (nil, lastError)
    }

    /// Resolves an image modifier in O(1) by its `baseName`.
    public func resolveImageModifier(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> AnyRuntimeImageModifier? {
        resolveImageModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves an image modifier in O(1) and returns the last parse error when registered factories reject `syntax`.
    public func resolveImageModifierWithDiagnostic(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> (modifier: AnyRuntimeImageModifier?, lastError: (any Error)?) {
        guard let factories = imageModifiers[name] else { return (nil, nil) }
        var lastError: (any Error)?
        for factory in factories.reversed() {
            do {
                return (try factory(syntax), nil)
            } catch {
                lastError = error
            }
        }
        return (nil, lastError)
    }

    /// Resolves a shape modifier in O(1) by its `baseName`.
    public func resolveShapeModifier(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> AnyRuntimeShapeModifier? {
        resolveShapeModifierWithDiagnostic(named: name, syntax: syntax).modifier
    }

    /// Resolves a shape modifier in O(1) and returns the last parse error when registered factories reject `syntax`.
    public func resolveShapeModifierWithDiagnostic(
        named name: String,
        syntax: FunctionCallExprSyntax
    ) -> (modifier: AnyRuntimeShapeModifier?, lastError: (any Error)?) {
        guard let factories = shapeModifiers[name] else { return (nil, nil) }
        var lastError: (any Error)?
        for factory in factories.reversed() {
            do {
                return (try factory(syntax), nil)
            } catch {
                lastError = error
            }
        }
        return (nil, lastError)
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

    // MARK: - Diagnostics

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
