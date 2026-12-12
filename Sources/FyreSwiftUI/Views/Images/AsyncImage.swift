//
//  AsyncImage.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Displays an image asynchronously loaded from a URL with context-specific `Image` modifiers.
///
/// ## Attributes
/// * `url` / `src` - Image URL to load (absolute or relative to the active tab URL).
/// * `scale` - Display scale (defaults to `1.0`).
/// * `image` - When used inside a `phase.success` template, renders the loaded `Image`.
/// * `error` - When used inside a `phase.failure` template, renders the error message.
///
/// ## Templates
/// * `phase.empty`
/// * `phase.success`
/// * `phase.failure`
struct AsyncImage: View {
    enum ResolvedURL: Equatable, Sendable {
        case empty
        case valid(URL)
        case invalid(raw: String)
    }

    let node: FyreNode

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.asyncImagePhase) private var phase

    init(node: FyreNode) {
        self.node = node
    }

    private static let detachedImageLoader = FyreImageLoader()

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeImageLoader: FyreImageLoader {
        activeSession?.engine.imageLoader ?? Self.detachedImageLoader
    }

    private static func resolveSingleURL(_ trimmed: String, baseURL: URL?) -> URL? {
        guard URL(string: trimmed, encodingInvalidCharacters: false) != nil else {
            return nil
        }
        return FyreNode.sanitizedURL(
            from: trimmed,
            relativeTo: baseURL,
            allowedSchemes: FyreNode.remoteImageAllowedURLSchemes
        )
    }

    @MainActor
    static func resolveURL(for node: FyreNode, baseURL: URL?) -> ResolvedURL {
        var firstInvalid: String?

        if let rawURL = node.attributeValue(for: "url") {
            let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if let resolved = resolveSingleURL(trimmed, baseURL: baseURL) {
                    return .valid(resolved)
                }
                firstInvalid = trimmed
            }
        }

        if let rawSrc = node.attributeValue(for: "src") {
            let trimmed = rawSrc.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if let resolved = resolveSingleURL(trimmed, baseURL: baseURL) {
                    return .valid(resolved)
                }
                if firstInvalid == nil {
                    firstInvalid = trimmed
                }
            }
        }

        if let firstInvalid {
            return .invalid(raw: firstInvalid)
        }
        return .empty
    }

    private func resolveScale() -> CGFloat {
        guard let parsed = FyreNumberParsing.parseFiniteDouble(node: node, attribute: "scale", session: activeSession) else {
            return 1.0
        }
        guard parsed > 0, CGFloat(parsed).isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored non-positive AsyncImage scale=\"\(parsed)\" (must be > 0) — fell back to 1.0.",
                hint: "Provide a positive finite value (> 0) for 'scale' on <AsyncImage>.",
                node: node,
                session: activeSession,
                dedupeKey: "asyncimage-scale:\(node.id):\(parsed)",
                deferSessionRecord: true
            )
            return 1.0
        }
        return CGFloat(parsed)
    }

    private var isImagePlaceholder: Bool {
        node.boolAttribute("image")
    }

    private var isErrorPlaceholder: Bool {
        node.boolAttribute("error")
    }

    private func parseStyleOnce() -> ParsedModifierCollection? {
        guard let style = node.style, !style.isEmpty else {
            return nil
        }
        let parsed = activeModifierParser?.parse(style, resolvingAttributesOf: node)
            ?? ModifierParser.parseStatic(style, resolvingAttributesOf: node)
        FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: activeSession)
        return parsed
    }

    private func splitImageAndViewModifiers(
        from parsed: ParsedModifierCollection?
    ) -> (imageModifiers: [AnyRuntimeImageModifier], viewModifiers: ModifierCollection) {
        guard let parsed else {
            return ([], ModifierCollection())
        }
        var imageMods: [AnyRuntimeImageModifier] = []
        var viewMods: [AnyRuntimeViewModifier] = []
        var barrierReached = false

        for modifier in parsed.modifiers {
            if barrierReached {
                if let viewMod = modifier.viewModifier {
                    viewMods.append(viewMod)
                } else if modifier.imageModifier != nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Image-only modifier '\(modifier.rawSyntax)' cannot be applied after a View modifier — skipped.",
                        hint: "Move '.\(modifier.name)(...)' (such as .resizable()) before generic View modifiers like .frame() or .padding().",
                        node: node,
                        session: activeSession,
                        dedupeKey: "mod-image-order:\(node.id):\(modifier.rawSyntax)",
                        deferSessionRecord: true
                    )
                }
            } else if let imageMod = modifier.imageModifier {
                imageMods.append(imageMod)
            } else {
                barrierReached = true
                if let viewMod = modifier.viewModifier {
                    viewMods.append(viewMod)
                } else if modifier.issue == nil {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .modifier,
                        code: "FYRE-MOD-003",
                        message: "Modifier '\(modifier.rawSyntax)' is not supported on <AsyncImage> — skipped.",
                        hint: "This modifier applies only to another element type (such as Text or Shape).",
                        node: node,
                        session: activeSession,
                        dedupeKey: "mod-image-compat:\(node.id):\(modifier.rawSyntax)",
                        deferSessionRecord: true
                    )
                }
            }
        }

        return (imageMods, ModifierCollection(modifiers: viewMods))
    }

    private func bucketTemplates() -> (empty: [FyreNode], success: [FyreNode], failure: [FyreNode]) {
        var empty: [FyreNode] = []
        var success: [FyreNode] = []
        var failure: [FyreNode] = []
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
            case "phase.empty":
                empty.append(child)
            case "phase.success":
                success.append(child)
            case "phase.failure":
                failure.append(child)
            default:
                break
            }
        }
        return (empty, success, failure)
    }

    var body: some View {
        let parsedStyle = parseStyleOnce()

        if isImagePlaceholder {
            if case let .success(image) = phase {
                let (modifiedImage, viewModifiers) = parsedStyle?.applyToImage(image) ?? (image, .empty)
                modifiedImage.modifier(viewModifiers)
            }
        } else if isErrorPlaceholder {
            if case let .failure(error) = phase {
                let errorText = SwiftUI.Text(verbatim: error.localizedDescription)
                let (modifiedText, viewModifiers) = parsedStyle?.applyToText(errorText) ?? (errorText, .empty)
                modifiedText.modifier(viewModifiers)
            }
        } else {
            let split = splitImageAndViewModifiers(from: parsedStyle)
            let templates = bucketTemplates()
            let baseURL = FyreControlHelpers.activeURL(for: activeSession)
            let resolvedURL = Self.resolveURL(for: node, baseURL: baseURL)

            asyncImageContent(
                resolvedURL: resolvedURL,
                scale: resolveScale(),
                imageModifiers: split.imageModifiers,
                templates: templates
            )
            .modifier(split.viewModifiers)
        }
    }

    @ViewBuilder
    private func asyncImageContent(
        resolvedURL: ResolvedURL,
        scale: CGFloat,
        imageModifiers: [AnyRuntimeImageModifier],
        templates: (empty: [FyreNode], success: [FyreNode], failure: [FyreNode])
    ) -> some View {
        switch resolvedURL {
        case let .invalid(raw):
            let _ = FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Invalid or disallowed image URL \"\(raw)\" on <AsyncImage> (allowed schemes: http, https) — rendering failure fallback.",
                hint: "Provide a valid http or https URL in 'url' or 'src'.",
                node: node,
                session: activeSession,
                dedupeKey: "asyncimage-url:\(node.id):\(raw)",
                deferSessionRecord: true
            )
            let error = URLError(.badURL)
            SwiftUI.Group {
                if !templates.failure.isEmpty {
                    ForEach(FyreNode.disambiguatedChildren(templates.failure)) { item in
                        NodeView(node: item.node)
                    }
                    .environment(\.fyreStackAxis, nil)
                } else {
                    SwiftUI.Text(verbatim: error.localizedDescription)
                }
            }
            .environment(\.asyncImagePhase, .failure(error))

        case .empty, .valid:
            let targetURL: URL? = {
                if case let .valid(url) = resolvedURL {
                    return url
                }
                return nil
            }()

            FyreManagedAsyncImage(
                url: targetURL,
                scale: scale,
                loader: activeImageLoader
            ) { phase in
                SwiftUI.Group {
                    switch phase {
                    case .empty:
                        if !templates.empty.isEmpty {
                            ForEach(FyreNode.disambiguatedChildren(templates.empty)) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        } else {
                            SwiftUI.ProgressView().progressViewStyle(.circular)
                        }
                    case let .success(image):
                        if !templates.success.isEmpty {
                            ForEach(FyreNode.disambiguatedChildren(templates.success)) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        } else {
                            imageModifiers.reduce(image) { current, mod in
                                mod.imageBody(content: current)
                            }
                        }
                    case let .failure(error):
                        if !templates.failure.isEmpty {
                            ForEach(FyreNode.disambiguatedChildren(templates.failure)) { item in
                                NodeView(node: item.node)
                            }
                            .environment(\.fyreStackAxis, nil)
                        } else {
                            SwiftUI.Text(verbatim: error.localizedDescription)
                        }
                    @unknown default:
                        EmptyView()
                    }
                }
                .environment(\.asyncImagePhase, phase)
            }
        }
    }
}

/// Bridges ``FyreImageLoader`` (off-main-actor `ImageIO` decoding, request coalescing,
/// and memory-pressure-evictable LRU caching) into SwiftUI's `AsyncImagePhase` view contract.
@MainActor
private struct FyreManagedAsyncImage<Content: View>: View {
    private struct LoadKey: Equatable {
        let url: URL?
        let scale: CGFloat
    }

    let url: URL?
    let scale: CGFloat
    let loader: FyreImageLoader
    let content: (AsyncImagePhase) -> Content

    @State private var loadedURL: URL?
    @State private var loadedScale: CGFloat?
    @State private var phase: AsyncImagePhase = .empty

    init(
        url: URL?,
        scale: CGFloat,
        loader: FyreImageLoader,
        @ViewBuilder content: @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.scale = scale
        self.loader = loader
        self.content = content
    }

    private var effectivePhase: AsyncImagePhase {
        guard let url else {
            return .empty
        }
        if loadedURL == url, loadedScale == scale {
            return phase
        }
        if let cached = loader.cachedImage(for: url) {
            return .success(cached.swiftUIImage(scale: scale))
        }
        return .empty
    }

    var body: some View {
        content(effectivePhase)
            .task(id: LoadKey(url: url, scale: scale)) {
                guard let url else {
                    loadedURL = nil
                    loadedScale = nil
                    phase = .empty
                    return
                }
                if let cached = loader.cachedImage(for: url) {
                    loadedURL = url
                    loadedScale = scale
                    phase = .success(cached.swiftUIImage(scale: scale))
                    return
                }
                loadedURL = url
                loadedScale = scale
                phase = .empty
                do {
                    let decoded = try await loader.loadImage(from: url)
                    guard !Task.isCancelled else { return }
                    phase = .success(decoded.swiftUIImage(scale: scale))
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    phase = .failure(error)
                }
            }
    }
}

private extension EnvironmentValues {
    @Entry var asyncImagePhase: AsyncImagePhase = .empty
}
