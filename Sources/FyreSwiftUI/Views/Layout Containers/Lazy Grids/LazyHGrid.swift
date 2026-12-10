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

    /// Minimum positive floor for `.fixed(...)` and `.flexible(minimum:)` so tiny positive
    /// `Double` values (e.g. `1e-300`) never underflow to `0` on 32-bit `CGFloat` (watchOS).
    static let minimumPositiveDimension: CGFloat = 0.000_001

    /// Upper bound for finite grid dimensions to avoid overflow or layout hangs.
    static let maxFiniteDimension: CGFloat = 100_000.0

    private static let maxCacheEntries = 64
    private static let maxCachedInputLength = 4096

    private struct CachedParseResult: Sendable {
        let items: [GridItem]
        let droppedCount: Int
    }

    private struct CacheState: Sendable {
        var entries: [String: CachedParseResult] = [:]
        var order: [String] = []
    }

    private static let cache = Mutex(CacheState())

    /// Resolves parsed `[GridItem]` for `attributeName` on `node`, falling back to
    /// `[GridItem(.flexible())]` (and emitting `FYRE-ATTR-001` if the attribute was
    /// present and either parsed to empty or skipped invalid items).
    @MainActor
    static func resolveGridItems(
        attributeName: String,
        on node: FyreNode,
        session: FyreTabSession?
    ) -> [GridItem] {
        guard let raw = node.attributeValue(for: attributeName) else {
            return [GridItem(.flexible())]
        }
        let result = GridItemParseStrategy().parseDetailed(raw)
        if result.items.isEmpty {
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
        if result.droppedCount > 0 {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Skipped \(result.droppedCount) invalid grid item(s) in <\(node.tagName)> \(attributeName)=\"\(raw)\".",
                hint: "Verify each grid item uses valid 'flexible', 'fixed(...)', 'adaptive(...)', or JSON syntax.",
                node: node,
                session: session,
                dedupeKey: "grid-items-partial:\(node.id):\(attributeName):\(raw)",
                deferSessionRecord: true
            )
        }
        return result.items
    }

    func parse(_ value: String) throws -> [GridItem] {
        parseDetailed(value).items
    }

    private func parseDetailed(_ value: String) -> CachedParseResult {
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

    private func parseUncached(_ value: String) -> CachedParseResult {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return CachedParseResult(items: [], droppedCount: 0) }

        // Parse JSON array or single JSON object of grid items:
        // [{"size": "flexible"}, {"size": {"fixed": 100}}, {"size": {"adaptive": {"minimum": 50}}}]
        // or {"size": {"fixed": 100}}
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            guard let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data)
            else {
                return CachedParseResult(items: [], droppedCount: 1)
            }
            if let array = object as? [Any] {
                var dicts: [[String: Any]] = []
                var dropped = 0
                for element in array {
                    if let dict = element as? [String: Any] {
                        dicts.append(dict)
                    } else {
                        dropped += 1
                    }
                }
                let parsed = parseJSONItems(dicts)
                return CachedParseResult(items: parsed.items, droppedCount: parsed.droppedCount + dropped)
            }
            if let single = object as? [String: Any] {
                return parseJSONItems([single])
            }
            return CachedParseResult(items: [], droppedCount: 1)
        }

        return parseSimpleFormat(trimmed)
    }

    private func parseJSONItems(_ json: [[String: Any]]) -> CachedParseResult {
        var items: [GridItem] = []
        var dropped = 0
        for item in json {
            guard let parsed = parseSingleJSONItem(item) else {
                dropped += 1
                continue
            }
            items.append(parsed)
        }
        return CachedParseResult(items: items, droppedCount: dropped)
    }

    private func parseSingleJSONItem(_ item: [String: Any]) -> GridItem? {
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
                    guard let parsedMin = Self.positiveDimensionValue(rawMin, floor: Self.adaptiveMinimumFloor) else { return nil }
                    minimum = parsedMin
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

    private func parseSimpleFormat(_ value: String) -> CachedParseResult {
        let rawItems = Self.splitTopLevel(value, separator: ",")
        var items: [GridItem] = []
        var dropped = 0

        for rawItem in rawItems {
            let item = FyreContainerParsing.normalizeToken(rawItem)
            if item.isEmpty {
                dropped += 1
                continue
            }
            if item == "flexible" {
                items.append(GridItem(.flexible()))
            } else if item.hasPrefix("fixed("), item.hasSuffix(")") {
                var inner = item.dropFirst(6).dropLast()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if inner.hasPrefix("size:") {
                    inner = inner.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if let size = FyreNumberParsing.parseDouble(inner), size > 0 {
                    let clamped = Self.clampedPositiveDimension(size)
                    items.append(GridItem(.fixed(clamped)))
                } else {
                    dropped += 1
                }
            } else if item.hasPrefix("flexible("), item.hasSuffix(")") {
                let params = String(item.dropFirst(9).dropLast())
                if let bounds = Self.parseMinMaxParameters(
                    params,
                    defaultMin: 10,
                    minFloor: Self.minimumPositiveDimension,
                    allowEmpty: true
                ) {
                    items.append(GridItem(.flexible(minimum: bounds.minimum, maximum: bounds.maximum)))
                } else {
                    dropped += 1
                }
            } else if item.hasPrefix("adaptive("), item.hasSuffix(")") {
                let params = String(item.dropFirst(9).dropLast())
                if let bounds = Self.parseMinMaxParameters(
                    params,
                    defaultMin: nil,
                    minFloor: Self.adaptiveMinimumFloor,
                    allowEmpty: false
                ) {
                    items.append(GridItem(.adaptive(minimum: bounds.minimum, maximum: bounds.maximum)))
                } else {
                    dropped += 1
                }
            } else {
                dropped += 1
            }
        }

        return CachedParseResult(items: items, droppedCount: dropped)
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
            for part in commaParts {
                guard !part.isEmpty else { return nil }
                if part.hasPrefix("minimum:") {
                    guard minToken == nil else { return nil }
                    minToken = part.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if part.hasPrefix("maximum:") {
                    guard maxToken == nil else { return nil }
                    maxToken = part.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if minToken == nil {
                    minToken = part
                } else if maxToken == nil {
                    maxToken = part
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
            minimum = clampedPositiveDimension(parsed, floor: minFloor)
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

    private static func finiteDoubleValue(_ raw: Any?) -> Double? {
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
        return parsed
    }

    private static func clampedPositiveDimension(
        _ value: Double,
        floor: CGFloat = minimumPositiveDimension
    ) -> CGFloat {
        let clampedDouble = min(max(value, Double(floor)), Double(maxFiniteDimension))
        return CGFloat(clampedDouble)
    }

    private static func nonNegativeCGFloatValue(_ raw: Any?) -> CGFloat? {
        guard let value = finiteDoubleValue(raw), value >= 0 else { return nil }
        let clampedDouble = min(value, Double(maxFiniteDimension))
        return CGFloat(clampedDouble)
    }

    private static func positiveDimensionValue(
        _ raw: Any?,
        floor: CGFloat = minimumPositiveDimension
    ) -> CGFloat? {
        guard let value = finiteDoubleValue(raw), value > 0 else { return nil }
        return clampedPositiveDimension(value, floor: floor)
    }

    private static func safeMaxCGFloatValue(_ raw: Any?, minimum: CGFloat) -> CGFloat {
        if let str = raw as? String {
            let lower = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower == "inf" || lower == "infinity" || lower == ".infinity" {
                return .infinity
            }
        }
        guard let value = finiteDoubleValue(raw), value > 0 else { return .infinity }
        return clampedPositiveDimension(value, floor: minimum)
    }

    private static func parseMaxTokenStrict(_ token: String, minimum: CGFloat) -> CGFloat? {
        let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "inf" || lower == "infinity" || lower == ".infinity" {
            return .infinity
        }
        guard let parsed = FyreNumberParsing.parseDouble(token), parsed > 0 else { return nil }
        return clampedPositiveDimension(parsed, floor: minimum)
    }
}
