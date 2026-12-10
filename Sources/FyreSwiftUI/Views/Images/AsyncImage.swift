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

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private static func resolveSingleURL(_ trimmed: String, baseURL: URL?) -> URL? {
        guard URL(string: trimmed, encodingInvalidCharacters: false) != nil else {
            return nil
        }
        if let baseURL, let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            return resolved
        }
        return URL(string: trimmed, encodingInvalidCharacters: false)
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
        guard let style = node.style, !style.isEmpty, let parser = activeModifierParser else {
            return nil
        }
        let parsed = parser.parse(style)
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
        for child in node.children {
            switch child.attributes["template"] {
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
                if let parsedStyle {
                    let (modifiedImage, viewModifiers) = parsedStyle.applyToImage(image)
                    modifiedImage.modifier(viewModifiers)
                } else {
                    image
                }
            }
        } else if isErrorPlaceholder {
            if case let .failure(error) = phase {
                let errorText = SwiftUI.Text(verbatim: error.localizedDescription)
                if let parsedStyle {
                    let (modifiedText, viewModifiers) = parsedStyle.applyToText(errorText)
                    modifiedText.modifier(viewModifiers)
                } else {
                    errorText
                }
            }
        } else {
            let split = splitImageAndViewModifiers(from: parsedStyle)
            let templates = bucketTemplates()
            let baseURL = FyreControlHelpers.activeURL(for: activeSession)
            let resolvedURL = Self.resolveURL(for: node, baseURL: baseURL)

            if split.viewModifiers.modifiers.isEmpty {
                asyncImageContent(
                    resolvedURL: resolvedURL,
                    scale: resolveScale(),
                    imageModifiers: split.imageModifiers,
                    templates: templates
                )
            } else {
                asyncImageContent(
                    resolvedURL: resolvedURL,
                    scale: resolveScale(),
                    imageModifiers: split.imageModifiers,
                    templates: templates
                )
                .modifier(split.viewModifiers)
            }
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
                message: "Invalid image URL \"\(raw)\" on <AsyncImage> — rendering failure fallback.",
                hint: "Provide a properly encoded absolute or relative URL in 'url' or 'src'.",
                node: node,
                session: activeSession,
                dedupeKey: "asyncimage-url:\(node.id):\(raw)",
                deferSessionRecord: true
            )
            let error = URLError(.badURL)
            SwiftUI.Group {
                if !templates.failure.isEmpty {
                    ForEach(templates.failure, id: \.stableRenderID) { child in
                        NodeView(node: child)
                    }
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

            SwiftUI.AsyncImage(
                url: targetURL,
                scale: scale,
                transaction: SwiftUI.Transaction()
            ) { phase in
                SwiftUI.Group {
                    switch phase {
                    case .empty:
                        if !templates.empty.isEmpty {
                            ForEach(templates.empty, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        } else {
                            SwiftUI.ProgressView().progressViewStyle(.circular)
                        }
                    case let .success(image):
                        if !templates.success.isEmpty {
                            ForEach(templates.success, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        } else {
                            imageModifiers.reduce(image) { current, mod in
                                mod.imageBody(content: current)
                            }
                        }
                    case let .failure(error):
                        if !templates.failure.isEmpty {
                            ForEach(templates.failure, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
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

private extension EnvironmentValues {
    @Entry var asyncImagePhase: AsyncImagePhase = .empty
}
