//
//  LabeledContent.swift
//  FyreSwiftUI
//

import Foundation
import SwiftUI

/// Presents an element with an associated label.
struct LabeledContent: View {
    let node: FyreNode

    enum FormattedValue: Equatable {
        case empty
        case dateTime(Date)
        case iso8601(Date)
        case url(URL)
        case number(Double)
        case percent(Double)
        case currency(Double, code: String)
        case name(PersonNameComponents, style: PersonNameComponents.FormatStyle.Style)
        case verbatim(String)
    }

    private var format: String? {
        node.attributeValue(for: "format")
    }

    private var hasValueAttribute: Bool {
        node.attributeValue(for: "value") != nil
    }

    var body: some View {
        if format != nil || (hasValueAttribute && !node.hasTemplate("content")) {
            SwiftUI.LabeledContent {
                Self.formattedValueText(for: node)
            } label: {
                node.childrenViews(in: "label", default: true)
                    .environment(\.fyreStackAxis, nil)
            }
        } else {
            SwiftUI.LabeledContent {
                node.childrenViews(in: "content", default: true)
                    .environment(\.fyreStackAxis, nil)
            } label: {
                node.childrenViews(in: "label")
                    .environment(\.fyreStackAxis, nil)
            }
        }
    }

    /// Formats the `value` attribute according to `format` directly into a `SwiftUI.Text`
    /// without instantiating `TextView(node:)` (so `node.style` is never double-applied and
    /// child label nodes are never echoed as the value).
    @MainActor
    static func formattedValueText(for node: FyreNode) -> SwiftUI.Text {
        switch resolveFormattedValue(for: node) {
        case .empty:
            return SwiftUI.Text(verbatim: "")
        case .dateTime(let date):
            return SwiftUI.Text(date, format: .dateTime)
        case .iso8601(let date):
            return SwiftUI.Text(date, format: .iso8601)
        case .url(let url):
            return SwiftUI.Text(url, format: .url)
        case .number(let number):
            return SwiftUI.Text(number, format: .number)
        case .percent(let number):
            return SwiftUI.Text(number, format: .percent)
        case .currency(let number, let code):
            return SwiftUI.Text(number, format: .currency(code: code))
        case .name(let components, let style):
            return SwiftUI.Text(components, format: .name(style: style))
        case .verbatim(let raw):
            return SwiftUI.Text(verbatim: raw)
        }
    }

    @MainActor
    static func resolveFormattedValue(for node: FyreNode) -> FormattedValue {
        guard let rawValue = node.attributeValue(for: "value") else {
            return .empty
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .verbatim(rawValue)
        }

        let normalizedFormat = node.attributeValue(for: "format")
            .map(FyreContainerParsing.normalizeToken) ?? ""

        switch normalizedFormat {
        case "dateTime":
            if let parsedDate = FyreDateParsing.parseISO8601DateTime(trimmed)
                ?? (try? Date(trimmed, strategy: .dateTime))
            {
                return .dateTime(parsedDate)
            }
            return .verbatim(rawValue)
        case "url":
            if let url = URL(string: trimmed) {
                return .url(url)
            }
            return .verbatim(rawValue)
        case "iso8601":
            if let parsedDate = FyreDateParsing.parseISO8601DateTime(trimmed) {
                return .iso8601(parsedDate)
            }
            return .verbatim(rawValue)
        case "number":
            if let number = FyreNumberParsing.parseDouble(trimmed) {
                return .number(number)
            }
            return .verbatim(rawValue)
        case "percent":
            if let number = FyreNumberParsing.parseDouble(trimmed) {
                return .percent(number)
            }
            return .verbatim(rawValue)
        case "currency":
            if let code = node.attributeValue(for: "currencyCode")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !code.isEmpty,
               let number = FyreNumberParsing.parseDouble(trimmed)
            {
                return .currency(number, code: code)
            }
            return .verbatim(rawValue)
        case "name":
            if let components = try? PersonNameComponents(trimmed) {
                return .name(components, style: parseNameStyle(node.attributeValue(for: "nameStyle")))
            }
            return .verbatim(rawValue)
        default:
            return .verbatim(rawValue)
        }
    }

    private static func parseNameStyle(_ raw: String?) -> PersonNameComponents.FormatStyle.Style {
        guard let raw else { return .medium }
        switch FyreContainerParsing.normalizeToken(raw) {
        case "abbreviated":
            return .abbreviated
        case "long":
            return .long
        case "medium":
            return .medium
        case "short":
            return .short
        default:
            return .medium
        }
    }
}
