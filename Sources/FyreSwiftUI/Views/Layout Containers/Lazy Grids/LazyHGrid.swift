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
        node.attributeValue(for: "spacing").flatMap(Double.init).map { CGFloat($0) }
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
                if let fixed = Self.cgFloatValue(sizeDict["fixed"]) {
                    return GridItem(.fixed(fixed), spacing: spacing, alignment: alignment)
                } else if let flexibleDict = sizeDict["flexible"] as? [String: Any] {
                    let minimum = Self.cgFloatValue(flexibleDict["minimum"]) ?? 10
                    let maximum = Self.cgFloatValue(flexibleDict["maximum"]) ?? .infinity
                    return GridItem(.flexible(minimum: minimum, maximum: maximum), spacing: spacing, alignment: alignment)
                } else if let adaptiveDict = sizeDict["adaptive"] as? [String: Any] {
                    let minimum = Self.cgFloatValue(adaptiveDict["minimum"]) ?? 10
                    let maximum = Self.cgFloatValue(adaptiveDict["maximum"]) ?? .infinity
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
                if let size = Double(numberString) {
                    return GridItem(.fixed(CGFloat(size)))
                }
            } else if item.hasPrefix("flexible("), item.hasSuffix(")") {
                let params = item.dropFirst(9).dropLast()
                let parts = params.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                if let first = parts.first, let min = Double(first) {
                    let max = parts.count >= 2 ? (Double(parts[1]) ?? .infinity) : .infinity
                    return GridItem(.flexible(minimum: CGFloat(min), maximum: CGFloat(max)))
                }
            } else if item.hasPrefix("adaptive("), item.hasSuffix(")") {
                let params = item.dropFirst(9).dropLast()
                let parts = params.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                if let first = parts.first, let min = Double(first) {
                    let max = parts.count >= 2 ? (Double(parts[1]) ?? .infinity) : .infinity
                    return GridItem(.adaptive(minimum: CGFloat(min), maximum: CGFloat(max)))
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
        if let value = raw as? Double {
            return CGFloat(value)
        }
        if let value = raw as? Int {
            return CGFloat(value)
        }
        if let value = raw as? NSNumber {
            return CGFloat(value.doubleValue)
        }
        return nil
    }
}
