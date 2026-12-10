//
//  LazyHGrid.swift
//  FyreSwiftUI
//

#if canImport(CoreFoundation)
import CoreFoundation
#endif
import Foundation
import SwiftUI
import Synchronization

/// Grid that grows horizontally.
struct LazyHGrid: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var rows: [GridItem] {
        GridItemParseStrategy.resolveGridItems(
            attributeName: "rows",
            on: node,
            session: activeSession
        )
    }

    private var alignment: VerticalAlignment {
        node.attributeValue(for: "alignment", strategy: VerticalAlignmentParseStrategy()) ?? .center
    }

    private var spacing: CGFloat? {
        node.nonNegativeCGFloat(for: "spacing")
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
                .environment(\.fyreStackAxis, nil)
        }
    }
}

struct GridItemParseStrategy: ParseStrategy, Sendable {
    /// Minimum safe floor for `.adaptive(minimum:)` to prevent SwiftUI division/OOM hangs.
    static let adaptiveMinimumFloor: CGFloat = 1.0

    /// Upper bound for finite grid dimensions to avoid overflow or layout hangs.
    static let maxFiniteDimension: CGFloat = 100_000.0

    private static let maxCacheEntries = 64
    private static let maxCachedInputLength = 4096

    private struct CacheState: Sendable {
        var entries: [String: [GridItem]] = [:]
        var order: [String] = []
    }

    private static let cache = Mutex(CacheState())

    /// Resolves parsed `[GridItem]` for `attributeName` on `node`, falling back to
    /// `[GridItem(.flexible())]` (and emitting `FYRE-ATTR-001` if the attribute was
    /// present but parsed to an empty array).
    @MainActor
    static func resolveGridItems(
        attributeName: String,
        on node: FyreNode,
        session: FyreTabSession?
    ) -> [GridItem] {
        guard let raw = node.attributeValue(for: attributeName) else {
            return [GridItem(.flexible())]
        }
        let parsed = (try? GridItemParseStrategy().parse(raw)) ?? []
        if !parsed.isEmpty {
            return parsed
        }
        FyreDiagnostics.emit(
            severity: .warning,
            category: .attribute,
            code: "FYRE-ATTR-001",
            message: "Ignored invalid or empty <\(node.tagName)> \(attributeName)=\"\(raw)\" — falling back to a single flexible item.",
            hint: "Provide valid grid items such as \(attributeName)=\"flexible, flexible\", \(attributeName)=\"adaptive(minimum: 80)\", or a JSON array.",
            node: node,
            session: session,
            dedupeKey: "grid-items:\(node.id):\(attributeName):\(raw)",
            deferSessionRecord: true
        )
        return [GridItem(.flexible())]
    }

    func parse(_ value: String) throws -> [GridItem] {
        if value.utf8.count <= Self.maxCachedInputLength,
           let cached = Self.cache.withLock({ $0.entries[value] })
        {
            return cached
        }

        let parsed = parseUncached(value)

        if value.utf8.count <= Self.maxCachedInputLength {
            Self.cache.withLock { state in
                if state.entries[value] == nil {
                    state.order.append(value)
                    if state.order.count > Self.maxCacheEntries {
                        let evicted = state.order.removeFirst()
                        state.entries.removeValue(forKey: evicted)
                    }
                }
                state.entries[value] = parsed
            }
        }

        return parsed
    }

    private func parseUncached(_ value: String) -> [GridItem] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // Parse JSON array of grid items:
        // [{"size": "flexible"}, {"size": {"fixed": 100}}, {"size": {"adaptive": {"minimum": 50}}}]
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            guard let data = trimmed.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else {
                return []
            }
            return parseJSONItems(json)
        }

        return parseSimpleFormat(trimmed)
    }

    private func parseJSONItems(_ json: [[String: Any]]) -> [GridItem] {
        json.compactMap { item -> GridItem? in
            guard let size = item["size"] else { return nil }

            let spacing = Self.nonNegativeCGFloatValue(item["spacing"])
            let alignment = FyreContainerParsing.parseAlignment(item["alignment"] as? String)

            if let sizeString = size as? String {
                switch FyreContainerParsing.normalizeToken(sizeString) {
                case "flexible":
                    return GridItem(.flexible(), spacing: spacing, alignment: alignment)
                default:
                    return nil
                }
            } else if let sizeDict = size as? [String: Any] {
                if let rawFixed = sizeDict["fixed"] {
                    guard let fixed = Self.positiveDimensionValue(rawFixed) else { return nil }
                    return GridItem(.fixed(fixed), spacing: spacing, alignment: alignment)
                } else if let flexibleDict = sizeDict["flexible"] as? [String: Any] {
                    let minimum: CGFloat
                    if let rawMin = flexibleDict["minimum"] {
                        guard let parsedMin = Self.positiveDimensionValue(rawMin) else { return nil }
                        minimum = parsedMin
                    } else {
                        minimum = 10
                    }
                    if let rawMax = flexibleDict["maximum"], Self.isBoolean(rawMax) {
                        return nil
                    }
                    let maximum = Self.safeMaxCGFloatValue(flexibleDict["maximum"], minimum: minimum)
                    return GridItem(.flexible(minimum: minimum, maximum: maximum), spacing: spacing, alignment: alignment)
                } else if let adaptiveDict = sizeDict["adaptive"] as? [String: Any] {
                    let minimum: CGFloat
                    if let rawMin = adaptiveDict["minimum"] {
                        guard let parsedMin = Self.positiveDimensionValue(rawMin) else { return nil }
                        minimum = max(Self.adaptiveMinimumFloor, parsedMin)
                    } else {
                        minimum = 10
                    }
                    if let rawMax = adaptiveDict["maximum"], Self.isBoolean(rawMax) {
                        return nil
                    }
                    let maximum = Self.safeMaxCGFloatValue(adaptiveDict["maximum"], minimum: minimum)
                    // Guarantee minimum + (spacing ?? 0) >= 1.0 even defensively.
                    let safeSpacing: CGFloat? = spacing.flatMap { (minimum + $0) >= Self.adaptiveMinimumFloor ? $0 : nil }
                    return GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: safeSpacing, alignment: alignment)
                }
            }

            return nil
        }
    }

    private func parseSimpleFormat(_ value: String) -> [GridItem] {
        let rawItems = Self.splitTopLevel(value, separator: ",")
        return rawItems.compactMap { rawItem -> GridItem? in
            let item = FyreContainerParsing.normalizeToken(rawItem)
            if item.isEmpty {
                return nil
            }
            if item == "flexible" {
                return GridItem(.flexible())
            } else if item.hasPrefix("fixed("), item.hasSuffix(")") {
                var inner = item.dropFirst(6).dropLast()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if inner.hasPrefix("size:") {
                    inner = inner.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if let size = FyreNumberParsing.parseDouble(inner), size > 0 {
                    let clamped = min(CGFloat(size), Self.maxFiniteDimension)
                    return GridItem(.fixed(clamped))
                }
                return nil
            } else if item.hasPrefix("flexible("), item.hasSuffix(")") {
                let params = String(item.dropFirst(9).dropLast())
                guard let bounds = Self.parseMinMaxParameters(
                    params,
                    defaultMin: 10,
                    minFloor: 0.000_001,
                    allowEmpty: true
                ) else {
                    return nil
                }
                return GridItem(.flexible(minimum: bounds.minimum, maximum: bounds.maximum))
            } else if item.hasPrefix("adaptive("), item.hasSuffix(")") {
                let params = String(item.dropFirst(9).dropLast())
                guard let bounds = Self.parseMinMaxParameters(
                    params,
                    defaultMin: nil,
                    minFloor: Self.adaptiveMinimumFloor,
                    allowEmpty: false
                ) else {
                    return nil
                }
                return GridItem(.adaptive(minimum: bounds.minimum, maximum: bounds.maximum))
            }

            return nil
        }
    }

    private static func splitTopLevel(_ value: String, separator: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var parenDepth = 0

        for char in value {
            if char == "(" {
                parenDepth += 1
                current.append(char)
            } else if char == ")" {
                parenDepth = max(0, parenDepth - 1)
                current.append(char)
            } else if char == separator && parenDepth == 0 {
                result.append(current)
                current.removeAll(keepingCapacity: true)
            } else {
                current.append(char)
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    private static func parseMinMaxParameters(
        _ rawParams: String,
        defaultMin: CGFloat?,
        minFloor: CGFloat,
        allowEmpty: Bool
    ) -> (minimum: CGFloat, maximum: CGFloat)? {
        let trimmed = rawParams.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            guard allowEmpty, let defaultMin else { return nil }
            return (max(minFloor, defaultMin), .infinity)
        }

        let commaParts = trimmed.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var minToken: String?
        var maxToken: String?

        // Legacy colon-separated syntax: e.g. "50:150" or "80:infinity"
        if commaParts.count == 1,
           let single = commaParts.first,
           !single.hasPrefix("minimum:"),
           !single.hasPrefix("maximum:"),
           single.contains(":")
        {
            let colonParts = single.split(separator: ":").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard colonParts.count == 2 else { return nil }
            minToken = colonParts[0]
            maxToken = colonParts[1]
        } else {
            var positionalIndex = 0
            for part in commaParts {
                guard !part.isEmpty else { return nil }
                if part.hasPrefix("minimum:") {
                    guard minToken == nil else { return nil }
                    minToken = part.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if part.hasPrefix("maximum:") {
                    guard maxToken == nil else { return nil }
                    maxToken = part.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if positionalIndex == 0 {
                    guard minToken == nil else { return nil }
                    minToken = part
                    positionalIndex += 1
                } else if positionalIndex == 1 {
                    guard maxToken == nil else { return nil }
                    maxToken = part
                    positionalIndex += 1
                } else {
                    return nil
                }
            }
        }

        let minimum: CGFloat
        if let minToken {
            guard let parsed = FyreNumberParsing.parseDouble(minToken), parsed > 0 else {
                return nil
            }
            minimum = max(minFloor, min(CGFloat(parsed), maxFiniteDimension))
        } else if let defaultMin {
            minimum = max(minFloor, defaultMin)
        } else {
            return nil
        }

        let maximum: CGFloat
        if let maxToken {
            guard let parsedMax = parseMaxTokenStrict(maxToken, minimum: minimum) else {
                return nil
            }
            maximum = parsedMax
        } else {
            maximum = .infinity
        }

        return (minimum, maximum)
    }

    private static func isBoolean(_ raw: Any?) -> Bool {
        guard let raw else { return false }
        if raw is Bool {
            return true
        }
        if let number = raw as? NSNumber {
            #if canImport(CoreFoundation)
            if CFGetTypeID(number as CFTypeRef) == CFBooleanGetTypeID() {
                return true
            }
            #endif
            if type(of: number) == type(of: NSNumber(value: true)) {
                return true
            }
        }
        return false
    }

    private static func cgFloatValue(_ raw: Any?) -> CGFloat? {
        guard let raw, !isBoolean(raw) else { return nil }
        let parsed: Double?
        if let value = raw as? Double {
            parsed = value
        } else if let value = raw as? Int {
            parsed = Double(value)
        } else if let value = raw as? Float {
            parsed = Double(value)
        } else if let value = raw as? NSNumber {
            parsed = value.doubleValue
        } else {
            parsed = nil
        }
        guard let parsed, parsed.isFinite else { return nil }
        return CGFloat(parsed)
    }

    private static func nonNegativeCGFloatValue(_ raw: Any?) -> CGFloat? {
        guard let value = cgFloatValue(raw), value >= 0 else { return nil }
        return min(value, maxFiniteDimension)
    }

    private static func positiveDimensionValue(_ raw: Any?) -> CGFloat? {
        guard let value = cgFloatValue(raw), value > 0 else { return nil }
        return min(value, maxFiniteDimension)
    }

    private static func safeMaxCGFloatValue(_ raw: Any?, minimum: CGFloat) -> CGFloat {
        if let str = raw as? String {
            let lower = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower == "inf" || lower == "infinity" || lower == ".infinity" {
                return .infinity
            }
        }
        guard let value = cgFloatValue(raw), value > 0 else { return .infinity }
        return max(minimum, min(value, maxFiniteDimension))
    }

    private static func parseMaxTokenStrict(_ token: String, minimum: CGFloat) -> CGFloat? {
        let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "inf" || lower == "infinity" || lower == ".infinity" {
            return .infinity
        }
        guard let parsed = FyreNumberParsing.parseDouble(token), parsed > 0 else { return nil }
        return max(minimum, min(CGFloat(parsed), maxFiniteDimension))
    }
}
