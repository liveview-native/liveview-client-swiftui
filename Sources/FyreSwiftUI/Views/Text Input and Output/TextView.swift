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

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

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
        modifierParser ?? fyreContext.modifierParser
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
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
        let baseText = buildText(using: parser, session: resolvedSession)
        if let style = node.style, !style.isEmpty, let parser {
            let parsed = parser.parse(style)
            let _ = FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: resolvedSession)
            let (modifiedText, viewModifiers) = parsed.applyToText(baseText)
            modifiedText.modifier(viewModifiers)
        } else {
            baseText
        }
    }

    /// Returns the text content with text-specific modifiers applied, preserving `SwiftUI.Text`
    /// for inline nested composition.
    var textContent: SwiftUI.Text {
        textContent(using: nil, session: nil)
    }

    func textContent(using parser: ModifierParser?, session: FyreTabSession? = nil) -> SwiftUI.Text {
        let baseText = buildText(using: parser, session: session)
        if let style = node.style, !style.isEmpty {
            let parsed = parser?.parse(style) ?? ModifierParser.parseStatic(style)
            FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: session)
            let (modifiedText, _) = parsed.applyToText(baseText)
            return modifiedText
        } else {
            return baseText
        }
    }

    /// Constructs an inline `<Link>` `AttributedString` directly without Markdown interpolation,
    /// safely preserving URLs containing `)` and literal Markdown metacharacters in the link text.
    @MainActor
    static func inlineLinkAttributedString(
        for child: FyreNode,
        baseURL: URL?
    ) -> AttributedString {
        let normalizedLabel = Self.normalizeTextSegment(
            child.textContent,
            isFirst: true,
            isLast: true,
            isNested: true
        )
        var attributed = AttributedString(normalizedLabel)
        let resolvedURL = FyreControlHelpers.resolveURL(
            child.attributeValue(for: "destination"),
            relativeTo: baseURL
        ) ?? FyreControlHelpers.resolveURL(
            child.attributeValue(for: "href"),
            relativeTo: baseURL
        )
        if let resolvedURL {
            attributed.link = resolvedURL
        }
        return attributed
    }

    private func buildText(using parser: ModifierParser?, session: FyreTabSession?) -> SwiftUI.Text {
        if let content {
            return SwiftUI.Text(content)
        } else if let verbatim {
            return SwiftUI.Text(verbatim: verbatim)
        } else if let date {
            return SwiftUI.Text(date, style: dateStyle)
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
            return SwiftUI.Text(lower...upper)
        } else if let markdown {
            let options = AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
            if let attributed = try? AttributedString(markdown: markdown, options: options) {
                return SwiftUI.Text(attributed)
            }
            return SwiftUI.Text(verbatim: markdown)
        } else if let format {
            let innerText = value ?? node.textContent.trimmingCharacters(in: .whitespacesAndNewlines)
            switch format {
            case "dateTime":
                if let parsedDate = FyreDateParsing.parseISO8601DateTime(innerText)
                    ?? (try? Date(innerText, strategy: .dateTime)) {
                    return SwiftUI.Text(parsedDate, format: .dateTime)
                }
                return SwiftUI.Text(innerText)
            case "url":
                if let url = URL(string: innerText) {
                    return SwiftUI.Text(url, format: .url)
                }
                return SwiftUI.Text(innerText)
            case "iso8601":
                if let parsedDate = FyreDateParsing.parseISO8601DateTime(innerText) {
                    return SwiftUI.Text(parsedDate, format: .iso8601)
                }
                return SwiftUI.Text(innerText)
            case "number":
                if let number = FyreNumberParsing.parseDouble(innerText) {
                    return SwiftUI.Text(number, format: .number)
                }
                return SwiftUI.Text(innerText)
            case "percent":
                if let number = FyreNumberParsing.parseDouble(innerText) {
                    return SwiftUI.Text(number, format: .percent)
                }
                return SwiftUI.Text(innerText)
            case "currency":
                if let code = currencyCode,
                   !code.isEmpty,
                   let number = FyreNumberParsing.parseDouble(innerText) {
                    return SwiftUI.Text(number, format: .currency(code: code))
                }
                return SwiftUI.Text(innerText)
            case "name":
                if let nameComponents = try? PersonNameComponents(innerText) {
                    return SwiftUI.Text(nameComponents, format: .name(style: nameStyle))
                }
                return SwiftUI.Text(innerText)
            default:
                return SwiftUI.Text(innerText)
            }
        } else {
            let children = node.nonTemplateChildren().filter { $0.kind != .comment }
            var parts: [SwiftUI.Text] = []
            parts.reserveCapacity(children.count)
            let baseURL = FyreControlHelpers.activeURL(for: session)

            for (index, child) in children.enumerated() {
                let isFirst = (index == 0)
                let isLast = (index == children.count - 1)

                switch child.kind {
                case .element:
                    switch child.tagName {
                    case "Text":
                        if depth < Self.maxNestingDepth {
                            parts.append(
                                TextView(node: child, isNested: true, depth: depth + 1)
                                    .textContent(using: parser, session: session)
                            )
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
                            parts.append(SwiftUI.Text(verbatim: child.textContent))
                        }
                    case "Link":
                        let attributed = Self.inlineLinkAttributedString(for: child, baseURL: baseURL)
                        var linkText = SwiftUI.Text(attributed)
                        if let linkStyle = child.style, !linkStyle.isEmpty {
                            let parsed = parser?.parse(linkStyle) ?? ModifierParser.parseStatic(linkStyle)
                            FyreDiagnostics.reportModifierIssues(parsed, style: linkStyle, on: child, session: session)
                            let (modifiedText, _) = parsed.applyToText(linkText)
                            linkText = modifiedText
                        }
                        parts.append(linkText)
                    case "Image":
                        if let image = ImageView(node: child).imageContent(using: parser) {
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
                case .text:
                    let normalized = Self.normalizeTextSegment(
                        child.textValue,
                        isFirst: isFirst,
                        isLast: isLast,
                        isNested: isNested
                    )
                    if !normalized.isEmpty {
                        parts.append(SwiftUI.Text(verbatim: normalized))
                    }
                default:
                    break
                }
            }

            guard let first = parts.first else {
                return SwiftUI.Text(verbatim: "")
            }
            return parts.dropFirst().reduce(first) { accumulated, next in
                SwiftUI.Text("\(accumulated)\(next)")
            }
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
