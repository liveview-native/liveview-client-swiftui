//
//  LazyHGrid.swift
//  FyreSwiftUI
//

import Foundation
import SwiftUI

/// Grid that grows horizontally.
struct LazyHGrid: View {
    let node: FyreNode

    private var rows: [GridItem] {
        node.attributeValue(for: "rows", strategy: GridItemParseStrategy()) ?? []
    }

    private var alignment: VerticalAlignment {
        node.attributeValue(for: "alignment", strategy: VerticalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        FyreNumberParsing.parseFiniteCGFloat(node.attributeValue(for: "spacing"))
    }

    private var pinnedViews: PinnedScrollableViews {
        node.attributeValue(for: "pinnedViews", strategy: PinnedScrollableViewsParseStrategy()) ?? []
    }

    var body: some View {
        SwiftUI.LazyHGrid(
            rows: rows,
            alignment: alignment,
            spacing: spacing,
            pinnedViews: pinnedViews
        ) {
            node.childrenViews()
        }
    }
}

struct GridItemParseStrategy: ParseStrategy, Sendable {
    func parse(_ value: String) throws -> [GridItem] {
        // Parse JSON array of grid items:
        // [{"size": "flexible"}, {"size": {"fixed": 100}}, {"size": {"adaptive": {"minimum": 50}}}]
        guard let data = value.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else {
            return parseSimpleFormat(value)
        }

        return json.compactMap { item -> GridItem? in
            guard let size = item["size"] else { return nil }

            let spacing = Self.cgFloatValue(item["spacing"])
            let alignment = parseAlignment(item["alignment"] as? String)

            if let sizeString = size as? String {
                switch sizeString {
                case "flexible":
                    return GridItem(.flexible(), spacing: spacing, alignment: alignment)
                default:
                    return GridItem(.flexible(), spacing: spacing, alignment: alignment)
                }
            } else if let sizeDict = size as? [String: Any] {
                if let fixed = Self.positiveCGFloatValue(sizeDict["fixed"]) {
                    return GridItem(.fixed(fixed), spacing: spacing, alignment: alignment)
                } else if let flexibleDict = sizeDict["flexible"] as? [String: Any] {
                    let minimum = Self.positiveCGFloatValue(flexibleDict["minimum"]) ?? 10
                    let maximum = Self.safeMaxCGFloatValue(flexibleDict["maximum"], minimum: minimum)
                    return GridItem(.flexible(minimum: minimum, maximum: maximum), spacing: spacing, alignment: alignment)
                } else if let adaptiveDict = sizeDict["adaptive"] as? [String: Any] {
                    let minimum = Self.positiveCGFloatValue(adaptiveDict["minimum"]) ?? 10
                    let maximum = Self.safeMaxCGFloatValue(adaptiveDict["maximum"], minimum: minimum)
                    return GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: spacing, alignment: alignment)
                }
            }

            return nil
        }
    }

    private func parseSimpleFormat(_ value: String) -> [GridItem] {
        let items = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return items.compactMap { item -> GridItem? in
            if item.isEmpty {
                return nil
            }
            if item == "flexible" {
                return GridItem(.flexible())
            } else if item.hasPrefix("fixed("), item.hasSuffix(")") {
                let numberString = item.dropFirst(6).dropLast().trimmingCharacters(in: .whitespaces)
                if let size = FyreNumberParsing.parseDouble(numberString), size > 0 {
                    return GridItem(.fixed(CGFloat(size)))
                }
            } else if item.hasPrefix("flexible("), item.hasSuffix(")") {
                let params = item.dropFirst(9).dropLast()
                let parts = params.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                if let first = parts.first, let minVal = FyreNumberParsing.parseDouble(first), minVal > 0 {
                    let maximum = parts.count >= 2
                        ? Self.parseMaxToken(parts[1], minimum: CGFloat(minVal))
                        : .infinity
                    return GridItem(.flexible(minimum: CGFloat(minVal), maximum: maximum))
                }
            } else if item.hasPrefix("adaptive("), item.hasSuffix(")") {
                let params = item.dropFirst(9).dropLast()
                let parts = params.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                if let first = parts.first, let minVal = FyreNumberParsing.parseDouble(first), minVal > 0 {
                    let maximum = parts.count >= 2
                        ? Self.parseMaxToken(parts[1], minimum: CGFloat(minVal))
                        : .infinity
                    return GridItem(.adaptive(minimum: CGFloat(minVal), maximum: maximum))
                }
            }

            return GridItem(.flexible())
        }
    }

    private func parseAlignment(_ value: String?) -> Alignment? {
        guard let value else { return nil }
        return try? AlignmentParseStrategy().parse(value)
    }

    private static func cgFloatValue(_ raw: Any?) -> CGFloat? {
        let parsed: Double?
        if let value = raw as? Double {
            parsed = value
        } else if let value = raw as? Int {
            parsed = Double(value)
        } else if let value = raw as? NSNumber {
            parsed = value.doubleValue
        } else {
            parsed = nil
        }
        guard let parsed, parsed.isFinite else { return nil }
        return CGFloat(parsed)
    }

    private static func positiveCGFloatValue(_ raw: Any?) -> CGFloat? {
        guard let value = cgFloatValue(raw), value > 0 else { return nil }
        return value
    }

    private static func safeMaxCGFloatValue(_ raw: Any?, minimum: CGFloat) -> CGFloat {
        guard let value = cgFloatValue(raw) else { return .infinity }
        return max(minimum, value)
    }

    private static func parseMaxToken(_ token: String, minimum: CGFloat) -> CGFloat {
        let lower = token.lowercased()
        if lower == "inf" || lower == "infinity" || lower == ".infinity" {
            return .infinity
        }
        guard let parsed = FyreNumberParsing.parseDouble(token) else { return .infinity }
        return max(minimum, CGFloat(parsed))
    }
}
