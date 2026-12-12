//
//  TextView.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Displays formatted or inline-composed text with context-specific `Text` modifiers.
///
/// ## Attributes
/// * `content`
/// * `verbatim`
/// * `markdown`
/// * `date` (ISO-8601 with optional fractional seconds & UTC/offset)
/// * `dateStyle` (`time`, `date`, `relative`, `offset`, `timer`)
/// * `date:start` / `dateStart` and `date:end` / `dateEnd`
/// * `value`
/// * `format` (`dateTime`, `url`, `iso8601`, `number`, `percent`, `currency`, `name`)
/// * `currencyCode`
/// * `nameStyle` (`abbreviated`, `long`, `medium`, `short`)
struct TextView: View {
    static let maxNestingDepth = 64

    let node: FyreNode

    private struct ResolvedTextResult {
        let text: SwiftUI.Text
        let plainText: String
        let externalLinkURLs: Set<URL>
    }

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreEngine.self) private var engine: FyreEngine?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private let isNested: Bool
    private let depth: Int

    init(node: FyreNode) {
        self.node = node
        self.isNested = false
        self.depth = 0
    }

    private init(node: FyreNode, isNested: Bool, depth: Int) {
        self.node = node
        self.isNested = isNested
        self.depth = depth
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeFontRegistry: FyreFontRegistry? {
        engine?.fontRegistry ?? fyreContext.engine?.fontRegistry ?? activeSession?.engine.fontRegistry
    }

    private var content: String? {
        node.attributeValue(for: "content")
    }

    private var verbatim: String? {
        node.attributeValue(for: "verbatim")
    }

    private var markdown: String? {
        node.attributeValue(for: "markdown")
    }

    private var date: Date? {
        node.attributeValue(for: "date").flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var dateStart: Date? {
        node.attributeValue(for: "date:start").flatMap(FyreDateParsing.parseISO8601DateTime)
            ?? node.attributeValue(for: "dateStart").flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var dateEnd: Date? {
        node.attributeValue(for: "date:end").flatMap(FyreDateParsing.parseISO8601DateTime)
            ?? node.attributeValue(for: "dateEnd").flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var value: String? {
        node.attributeValue(for: "value")
    }

    private var format: String? {
        node.attributeValue(for: "format")
    }

    private var currencyCode: String? {
        guard let raw = node.attributeValue(for: "currencyCode")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var nameStyle: PersonNameComponents.FormatStyle.Style {
        node.attributeValue(for: "nameStyle", strategy: PersonNameComponentsFormatStyleStyleParseStrategy()) ?? .medium
    }

    private var dateStyle: SwiftUI.Text.DateStyle {
        node.attributeValue(for: "dateStyle", strategy: DateStyleParseStrategy()) ?? .date
    }

    var body: some View {
        let parser = activeModifierParser
        let resolvedSession = activeSession
        let fontRegistry = activeFontRegistry
        let resolved = buildText(using: parser, session: resolvedSession, fontRegistry: fontRegistry)
        let (styledText, viewModifiers, shouldHideForBlockDisplay): (SwiftUI.Text, ModifierCollection, Bool) = {
            if node.hasEffectiveStyle {
                let parsed = parser?.parse(for: node)
                    ?? ModifierParser.parseStatic(for: node)
                if parsed.hasIssues {
                    FyreDiagnostics.reportModifierIssues(parsed, style: node.effectiveStyleDescription, on: node, session: resolvedSession)
                }
                return parsed.applyToTextWithFontDisplay(resolved.text, fontRegistry: fontRegistry)
            } else {
                return (resolved.text, .empty, false)
            }
        }()

        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        styledText
            .opacity(shouldHideForBlockDisplay ? 0 : 1)
            .modifier(viewModifiers)
            .environment(\.openURL, OpenURLAction { url in
                guard !frozen else {
                    return .handled
                }
                guard let scheme = url.scheme?.lowercased(),
                      FyreNode.linkAllowedURLSchemes.contains(scheme)
                else {
                    return .discarded
                }
                guard scheme == "http" || scheme == "https" else {
                    return .systemAction
                }
                if resolved.externalLinkURLs.contains(url) {
                    return .systemAction
                }
                if let resolvedSession {
                    resolvedSession.navigate(to: url)
                    return .handled
                }
                return .systemAction
            })
            .onAppear {
                reportRenderedText(resolved.plainText, session: resolvedSession)
            }
            .onChange(of: resolved.plainText) { _, newText in
                reportRenderedText(newText, session: resolvedSession)
            }
            .onChange(of: node.instanceID) { _, _ in
                reportRenderedText(resolved.plainText, session: resolvedSession)
            }
    }

    private func reportRenderedText(_ text: String, session: FyreTabSession?) {
        guard !isNested, !isFrozenSnapshot, !fyreContext.isFrozenSnapshot else { return }
        session?.updateRenderedText(text, for: node)
    }

    /// Returns the text content with text-specific modifiers applied, preserving `SwiftUI.Text`
    /// for inline nested composition.
    var textContent: SwiftUI.Text {
        textContent(using: nil, session: nil)
    }

    func textContent(
        using parser: ModifierParser?,
        session: FyreTabSession? = nil,
        fontRegistry: FyreFontRegistry? = nil
    ) -> SwiftUI.Text {
        textResult(using: parser, session: session, fontRegistry: fontRegistry).text
    }

    private func textResult(
        using parser: ModifierParser?,
        session: FyreTabSession? = nil,
        fontRegistry: FyreFontRegistry? = nil
    ) -> ResolvedTextResult {
        let baseResult = buildText(using: parser, session: session, fontRegistry: fontRegistry)
        if node.hasEffectiveStyle {
            let parsed = parser?.parse(for: node)
                ?? ModifierParser.parseStatic(for: node)
            if parsed.hasIssues {
                FyreDiagnostics.reportModifierIssues(parsed, style: node.effectiveStyleDescription, on: session.map { _ in node } ?? node, session: session)
            }
            let (modifiedText, _) = parsed.applyToText(baseResult.text, fontRegistry: fontRegistry)
            return ResolvedTextResult(
                text: modifiedText,
                plainText: baseResult.plainText,
                externalLinkURLs: baseResult.externalLinkURLs
            )
        } else {
            return baseResult
        }
    }

    /// Constructs an inline `<Link>` `AttributedString` directly without Markdown interpolation,
    /// safely preserving URLs containing `)` and literal Markdown metacharacters in the link text,
    /// falling back to `title` when child text is empty, and enforcing `linkAllowedURLSchemes`.
    @MainActor
    static func inlineLinkAttributedString(
        for child: FyreNode,
        baseURL: URL?
    ) -> AttributedString {
        var normalizedLabel = Self.normalizeTextSegment(
            child.textContent,
            isFirst: true,
            isLast: true,
            isNested: true
        )
        if normalizedLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let title = child.attributeValue(for: "title"), !title.isEmpty
        {
            normalizedLabel = title
        }
        var attributed = AttributedString(normalizedLabel)
        let resolvedURL = resolveInlineLinkURL(for: child, baseURL: baseURL)
        if let resolvedURL {
            attributed.link = resolvedURL
        }
        return attributed
    }

    @MainActor
    private static func resolveInlineLinkURL(for child: FyreNode, baseURL: URL?) -> URL? {
        if let dest = child.attributeValue(for: "destination"),
           !dest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return FyreNode.sanitizedURL(
                from: dest,
                relativeTo: baseURL,
                allowedSchemes: FyreNode.linkAllowedURLSchemes
            )
        }
        if let href = child.attributeValue(for: "href"),
           !href.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return FyreNode.sanitizedURL(
                from: href,
                relativeTo: baseURL,
                allowedSchemes: FyreNode.linkAllowedURLSchemes
            )
        }
        return nil
    }

    private func buildText(
        using parser: ModifierParser?,
        session: FyreTabSession?,
        fontRegistry: FyreFontRegistry? = nil
    ) -> ResolvedTextResult {
        if let content {
            return ResolvedTextResult(text: SwiftUI.Text(content), plainText: content, externalLinkURLs: [])
        } else if let verbatim {
            return ResolvedTextResult(text: SwiftUI.Text(verbatim: verbatim), plainText: verbatim, externalLinkURLs: [])
        } else if let date {
            let plain = node.attributeValue(for: "date") ?? date.formatted()
            return ResolvedTextResult(text: SwiftUI.Text(date, style: dateStyle), plainText: plain, externalLinkURLs: [])
        } else if let dateStart, let dateEnd {
            let lower: Date
            let upper: Date
            if dateStart <= dateEnd {
                lower = dateStart
                upper = dateEnd
            } else {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Normalized inverted date range on <Text> (dateStart > dateEnd).",
                    hint: "Ensure 'date:start'/'dateStart' is less than or equal to 'date:end'/'dateEnd'.",
                    node: node,
                    session: session,
                    dedupeKey: "text-daterange:\(node.id):\(dateStart.timeIntervalSinceReferenceDate):\(dateEnd.timeIntervalSinceReferenceDate)",
                    deferSessionRecord: true
                )
                lower = dateEnd
                upper = dateStart
            }
            let plain = "\(FyreDateParsing.formatISO8601DateTime(lower))…\(FyreDateParsing.formatISO8601DateTime(upper))"
            return ResolvedTextResult(text: SwiftUI.Text(lower...upper), plainText: plain, externalLinkURLs: [])
        } else if let markdown {
            let options = AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
            if let attributed = try? AttributedString(markdown: markdown, options: options) {
                return ResolvedTextResult(
                    text: SwiftUI.Text(attributed),
                    plainText: String(attributed.characters),
                    externalLinkURLs: []
                )
            }
            return ResolvedTextResult(text: SwiftUI.Text(verbatim: markdown), plainText: markdown, externalLinkURLs: [])
        } else if let format {
            let innerText = value ?? node.textContent.trimmingCharacters(in: .whitespacesAndNewlines)
            switch format {
            case "dateTime":
                if let parsedDate = FyreDateParsing.parseISO8601DateTime(innerText)
                    ?? (try? Date(innerText, strategy: .dateTime)) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(parsedDate, format: .dateTime),
                        plainText: parsedDate.formatted(.dateTime),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            case "url":
                if let url = URL(string: innerText) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(url, format: .url),
                        plainText: url.formatted(.url),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            case "iso8601":
                if let parsedDate = FyreDateParsing.parseISO8601DateTime(innerText) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(parsedDate, format: .iso8601),
                        plainText: parsedDate.formatted(.iso8601),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            case "number":
                if let number = FyreNumberParsing.parseDouble(innerText) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(number, format: .number),
                        plainText: number.formatted(.number),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            case "percent":
                if let number = FyreNumberParsing.parseDouble(innerText) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(number, format: .percent),
                        plainText: number.formatted(.percent),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            case "currency":
                if let code = currencyCode,
                   !code.isEmpty,
                   let number = FyreNumberParsing.parseDouble(innerText) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(number, format: .currency(code: code)),
                        plainText: number.formatted(.currency(code: code)),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            case "name":
                if let nameComponents = try? PersonNameComponents(innerText) {
                    return ResolvedTextResult(
                        text: SwiftUI.Text(nameComponents, format: .name(style: nameStyle)),
                        plainText: nameComponents.formatted(.name(style: nameStyle)),
                        externalLinkURLs: []
                    )
                }
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            default:
                return ResolvedTextResult(text: SwiftUI.Text(innerText), plainText: innerText, externalLinkURLs: [])
            }
        } else {
            enum InlinePiece {
                case text(String)
                case element(FyreNode)
            }

            // Exclude `.comment` and `.template` nodes BEFORE boundary trimming and coalesce
            // adjacent `.text` nodes so comments between words never create double spaces.
            let rawChildren = node.nonTemplateChildren().filter {
                $0.kind != .comment && $0.kind != .template
            }
            var pieces: [InlinePiece] = []
            pieces.reserveCapacity(rawChildren.count)
            for child in rawChildren {
                switch child.kind {
                case .text:
                    if case let .text(existing) = pieces.last {
                        pieces[pieces.count - 1] = .text(existing + child.textValue)
                    } else {
                        pieces.append(.text(child.textValue))
                    }
                case .element:
                    pieces.append(.element(child))
                default:
                    break
                }
            }

            var parts: [SwiftUI.Text] = []
            parts.reserveCapacity(pieces.count)
            var plainText = ""
            var externalLinkURLs: Set<URL> = []
            let baseURL = FyreControlHelpers.activeURL(for: session)

            for (index, piece) in pieces.enumerated() {
                let isFirst = (index == 0)
                let isLast = (index == pieces.count - 1)

                switch piece {
                case .element(let child):
                    switch child.tagName {
                    case "Text":
                        if depth < Self.maxNestingDepth {
                            let nested = TextView(node: child, isNested: true, depth: depth + 1)
                                .textResult(using: parser, session: session, fontRegistry: fontRegistry)
                            parts.append(nested.text)
                            plainText.append(nested.plainText)
                            externalLinkURLs.formUnion(nested.externalLinkURLs)
                        } else {
                            FyreDiagnostics.emit(
                                severity: .warning,
                                category: .view,
                                code: "FYRE-VIEW-002",
                                message: "Nested <Text> exceeded maximum depth (\(Self.maxNestingDepth)) — flattening remaining text.",
                                hint: "Reduce deeply nested <Text> elements.",
                                node: child,
                                session: session,
                                dedupeKey: "text-depth:\(child.id)",
                                deferSessionRecord: true
                            )
                            let flattened = child.textContent
                            parts.append(SwiftUI.Text(verbatim: flattened))
                            plainText.append(flattened)
                        }
                    case "Link":
                        let attributed = Self.inlineLinkAttributedString(for: child, baseURL: baseURL)
                        if let resolvedURL = attributed.runs.first?.link,
                           child.boolAttribute("external") || child.attributeValue(for: "target") == "_blank"
                        {
                            externalLinkURLs.insert(resolvedURL)
                        }
                        var linkText = SwiftUI.Text(attributed)
                        if child.hasEffectiveStyle {
                            let parsed = parser?.parse(for: child)
                                ?? ModifierParser.parseStatic(for: child)
                            if parsed.hasIssues {
                                FyreDiagnostics.reportModifierIssues(parsed, style: child.effectiveStyleDescription, on: child, session: session)
                            }
                            let (modifiedText, _) = parsed.applyToText(linkText, fontRegistry: fontRegistry)
                            linkText = modifiedText
                        }
                        parts.append(linkText)
                        plainText.append(String(attributed.characters))
                    case "Image":
                        if let image = ImageView(node: child).imageContent(using: parser, session: session) {
                            parts.append(SwiftUI.Text("\(image)"))
                        }
                    default:
                        FyreDiagnostics.emit(
                            severity: .warning,
                            category: .view,
                            code: "FYRE-VIEW-002",
                            message: "Unsupported child element '<\(child.tagName)>' inside <Text> — only <Text>, <Link>, and <Image> can be composed inline.",
                            hint: "Move '<\(child.tagName)>' outside <Text> or wrap siblings in an <HStack>.",
                            node: child,
                            session: session,
                            dedupeKey: "text-child:\(node.id):\(child.id):\(child.tagName)",
                            deferSessionRecord: true
                        )
                    }
                case .text(let rawText):
                    let normalized = Self.normalizeTextSegment(
                        rawText,
                        isFirst: isFirst,
                        isLast: isLast,
                        isNested: isNested
                    )
                    if !normalized.isEmpty {
                        parts.append(SwiftUI.Text(verbatim: normalized))
                        plainText.append(normalized)
                    }
                }
            }

            guard let first = parts.first else {
                return ResolvedTextResult(
                    text: SwiftUI.Text(verbatim: ""),
                    plainText: plainText,
                    externalLinkURLs: externalLinkURLs
                )
            }
            let combined = parts.dropFirst().reduce(first) { accumulated, next in
                SwiftUI.Text("\(accumulated)\(next)")
            }
            return ResolvedTextResult(
                text: combined,
                plainText: plainText,
                externalLinkURLs: externalLinkURLs
            )
        }
    }

    /// Collapses template whitespace runs into single spaces while preserving meaningful spaces
    /// between inline spans and trimming leading/trailing template indentation on block edges.
    static func normalizeTextSegment(
        _ raw: String,
        isFirst: Bool,
        isLast: Bool,
        isNested: Bool
    ) -> String {
        guard !raw.isEmpty else { return "" }

        var collapsed = ""
        collapsed.reserveCapacity(raw.count)
        var previousWasWhitespace = false

        for character in raw {
            if character.isWhitespace {
                if !previousWasWhitespace {
                    collapsed.append(" ")
                    previousWasWhitespace = true
                }
            } else {
                collapsed.append(character)
                previousWasWhitespace = false
            }
        }

        let startsWithNewline = raw.prefix(while: { $0.isWhitespace }).contains(where: \.isNewline)
        let endsWithNewline = raw.reversed().prefix(while: { $0.isWhitespace }).contains(where: \.isNewline)

        if isFirst && (!isNested || startsWithNewline) && collapsed.first == " " {
            collapsed.removeFirst()
        }
        if isLast && (!isNested || endsWithNewline) && collapsed.last == " " {
            collapsed.removeLast()
        }

        return collapsed
    }
}

/// A style for formatting a date.
///
/// Possible values:
/// * `time`
/// * `date`
/// * `relative`
/// * `offset`
/// * `timer`
struct DateStyleParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> SwiftUI.Text.DateStyle {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
        switch normalized {
        case "time":
            return .time
        case "date":
            return .date
        case "relative":
            return .relative
        case "offset":
            return .offset
        case "timer":
            return .timer
        default:
            throw FyreControlParseError()
        }
    }
}

struct PersonNameComponentsFormatStyleStyleParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> PersonNameComponents.FormatStyle.Style {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
        switch normalized {
        case "abbreviated":
            return .abbreviated
        case "long":
            return .long
        case "medium":
            return .medium
        case "short":
            return .short
        default:
            throw FyreControlParseError()
        }
    }
}
