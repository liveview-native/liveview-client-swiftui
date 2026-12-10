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
    let node: FyreNode

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private let isNested: Bool

    init(node: FyreNode) {
        self.node = node
        self.isNested = false
    }

    private init(node: FyreNode, isNested: Bool) {
        self.node = node
        self.isNested = isNested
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
        let raw = node.attributeValue(for: "date:start") ?? node.attributeValue(for: "dateStart")
        return raw.flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var dateEnd: Date? {
        let raw = node.attributeValue(for: "date:end") ?? node.attributeValue(for: "dateEnd")
        return raw.flatMap(FyreDateParsing.parseISO8601DateTime)
    }

    private var value: String? {
        node.attributeValue(for: "value")
    }

    private var format: String? {
        node.attributeValue(for: "format")
    }

    private var currencyCode: String? {
        node.attributeValue(for: "currencyCode")
    }

    private var nameStyle: PersonNameComponents.FormatStyle.Style {
        node.attributeValue(for: "nameStyle", strategy: PersonNameComponentsFormatStyleStyleParseStrategy()) ?? .medium
    }

    private var dateStyle: SwiftUI.Text.DateStyle {
        node.attributeValue(for: "dateStyle", strategy: DateStyleParseStrategy()) ?? .date
    }

    var body: some View {
        let baseText = buildText(using: modifierParser)
        if let style = node.style, !style.isEmpty, let modifierParser {
            let parsed = modifierParser.parse(style)
            let _ = FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: session)
            let (modifiedText, viewModifiers) = parsed.applyToText(baseText)
            modifiedText.modifier(viewModifiers)
        } else {
            baseText
        }
    }

    /// Returns the text content with text-specific modifiers applied, preserving `SwiftUI.Text`
    /// for inline nested composition.
    var textContent: SwiftUI.Text {
        textContent(using: nil)
    }

    func textContent(using parser: ModifierParser?) -> SwiftUI.Text {
        let baseText = buildText(using: parser)
        if let style = node.style, !style.isEmpty {
            let parsed = parser?.parse(style) ?? ModifierParser.parseStatic(style)
            let (modifiedText, _) = parsed.applyToText(baseText)
            return modifiedText
        } else {
            return baseText
        }
    }

    private func buildText(using parser: ModifierParser?) -> SwiftUI.Text {
        if let content {
            return SwiftUI.Text(content)
        } else if let verbatim {
            return SwiftUI.Text(verbatim: verbatim)
        } else if let date {
            return SwiftUI.Text(date, style: dateStyle)
        } else if let dateStart, let dateEnd, dateStart <= dateEnd {
            return SwiftUI.Text(dateStart...dateEnd)
        } else if let markdown {
            if let attributed = try? AttributedString(markdown: markdown) {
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
            let children = node.nonTemplateChildren()
            var parts: [SwiftUI.Text] = []
            parts.reserveCapacity(children.count)

            for (index, child) in children.enumerated() {
                let isFirst = (index == 0)
                let isLast = (index == children.count - 1)

                switch child.kind {
                case .element:
                    switch child.tagName {
                    case "Text":
                        parts.append(TextView(node: child, isNested: true).textContent(using: parser))
                    case "Link":
                        let linkLabel = child.textContent.trimmingCharacters(in: .whitespacesAndNewlines)
                        let destination = child.attributeValue(for: "destination")
                            ?? child.attributeValue(for: "href")
                            ?? ""
                        if !destination.isEmpty,
                           let attributed = try? AttributedString(markdown: "[\(linkLabel)](\(destination))") {
                            parts.append(SwiftUI.Text(attributed))
                        } else {
                            parts.append(SwiftUI.Text(verbatim: linkLabel))
                        }
                    case "Image":
                        if let image = ImageView(node: child).imageContent(using: parser) {
                            parts.append(SwiftUI.Text("\(image)"))
                        }
                    default:
                        break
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
struct DateStyleParseStrategy: ParseStrategy {
    func parse(_ value: String) throws -> SwiftUI.Text.DateStyle {
        let normalized = value.hasPrefix(".") ? String(value.dropFirst()) : value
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

struct PersonNameComponentsFormatStyleStyleParseStrategy: ParseStrategy {
    func parse(_ value: String) throws -> PersonNameComponents.FormatStyle.Style {
        let normalized = value.hasPrefix(".") ? String(value.dropFirst()) : value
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
