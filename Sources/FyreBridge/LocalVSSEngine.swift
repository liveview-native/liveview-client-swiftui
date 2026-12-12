import Foundation
import Synchronization

// MARK: - Memoized @supports Capability Cache (§9.3)

/// Thread-safe, lock-disciplined memoization cache for VSS `@supports (...)` queries (§9.3).
///
/// Never holds its internal mutex while invoking ``FyreDialectCapabilities/supportsModifierSignature``.
public final class VSSSupportsCache: Sendable {
    private let storage = Mutex<[String: Bool]>([:])

    public init() {}

    /// Clears all memoized `@supports` probe results.
    public func clear() {
        storage.withLock { $0.removeAll(keepingCapacity: false) }
    }

    /// Evaluates a parsed ``VSSSupportsCondition`` against `capabilities`, memoizing every
    /// element, bare modifier, and signature-level probe result by normalized query string.
    public func evaluate(
        _ condition: VSSSupportsCondition,
        capabilities: FyreDialectCapabilities?
    ) -> Bool {
        switch condition {
        case .invalid:
            return false

        case let .not(inner):
            if case .invalid = inner {
                return false
            }
            return !evaluate(inner, capabilities: capabilities)

        case let .and(items):
            guard !items.isEmpty else { return false }
            for item in items {
                if !evaluate(item, capabilities: capabilities) {
                    return false
                }
            }
            return true

        case let .or(items):
            guard !items.isEmpty else { return false }
            for item in items {
                if evaluate(item, capabilities: capabilities) {
                    return true
                }
            }
            return false

        case let .element(tagName):
            guard let capabilities else { return false }
            let key = "element:\(tagName)"
            if let cached = storage.withLock({ $0[key] }) {
                return cached
            }
            let supported = capabilities.supportedElements.contains(tagName)
            storage.withLock { $0[key] = supported }
            return supported

        case let .modifier(name, arguments, normalizedQuery):
            guard let capabilities else { return false }
            if arguments == nil {
                let key = "mod:\(normalizedQuery)"
                if let cached = storage.withLock({ $0[key] }) {
                    return cached
                }
                let supported = capabilities.supportedModifiers.contains(name)
                storage.withLock { $0[key] = supported }
                return supported
            } else {
                let key = "sig:\(normalizedQuery)"
                if let cached = storage.withLock({ $0[key] }) {
                    return cached
                }
                // Invoke signature oracle completely outside any mutex.
                let supported: Bool
                if let probe = capabilities.supportsModifierSignature {
                    supported = probe(normalizedQuery)
                } else {
                    supported = capabilities.supportedModifiers.contains(name)
                }
                storage.withLock { $0[key] = supported }
                return supported
            }
        }
    }
}

// MARK: - Media Query Evaluator (§9.2)

/// Evaluates CSS Media Queries Level 4/5 and VSS native platform features against
/// ``FyreClientProfile`` and optional ``FyreViewportMetrics``.
public enum VSSMediaEvaluator {
    private enum KleeneBool {
        case yes
        case no
        case unknown

        var negated: KleeneBool {
            switch self {
            case .yes: return .no
            case .no: return .yes
            case .unknown: return .unknown
            }
        }
    }

    public static func evaluate(
        _ queryList: VSSMediaQueryList,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> Bool {
        for query in queryList.queries {
            if evaluateSingle(query, profile: profile, viewport: viewport) {
                return true
            }
        }
        return false
    }

    private static func evaluateSingle(
        _ query: VSSMediaQuery,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> Bool {
        guard !query.isInvalid else { return false }

        var result: KleeneBool = .yes

        if let mediaType = query.mediaType {
            switch mediaType {
            case .all, .screen:
                result = .yes
            case .print, .speech, .other:
                result = .no
            }
        }

        if let condition = query.condition {
            let condResult = evaluateCondition(condition, profile: profile, viewport: viewport)
            result = kleeneAnd(result, condResult)
        }

        if query.negated {
            result = result.negated
        }

        return result == .yes
    }

    private static func evaluateCondition(
        _ condition: VSSMediaCondition,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> KleeneBool {
        switch condition {
        case .invalid:
            return .unknown

        case let .not(inner):
            return evaluateCondition(inner, profile: profile, viewport: viewport).negated

        case let .and(items):
            var acc: KleeneBool = .yes
            for item in items {
                acc = kleeneAnd(acc, evaluateCondition(item, profile: profile, viewport: viewport))
                if acc == .no { return .no }
            }
            return acc

        case let .or(items):
            var acc: KleeneBool = .no
            for item in items {
                acc = kleeneOr(acc, evaluateCondition(item, profile: profile, viewport: viewport))
                if acc == .yes { return .yes }
            }
            return acc

        case let .feature(feature):
            return evaluateFeature(feature, profile: profile, viewport: viewport)
        }
    }

    private static func kleeneAnd(_ lhs: KleeneBool, _ rhs: KleeneBool) -> KleeneBool {
        if lhs == .no || rhs == .no { return .no }
        if lhs == .yes && rhs == .yes { return .yes }
        return .unknown
    }

    private static func kleeneOr(_ lhs: KleeneBool, _ rhs: KleeneBool) -> KleeneBool {
        if lhs == .yes || rhs == .yes { return .yes }
        if lhs == .no && rhs == .no { return .no }
        return .unknown
    }

    private static func evaluateFeature(
        _ feature: VSSMediaFeature,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> KleeneBool {
        switch feature {
        case let .boolean(name):
            return evaluateBooleanFeature(name, profile: profile, viewport: viewport)

        case let .exact(name, rawValue):
            return evaluateExactFeature(name, value: rawValue, profile: profile, viewport: viewport)

        case let .range(name, comparisons):
            return evaluateRangeFeature(name, comparisons: comparisons, profile: profile, viewport: viewport)
        }
    }

    private static func evaluateBooleanFeature(
        _ name: String,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> KleeneBool {
        switch name {
        case "prefers-color-scheme":
            return .yes
        case "prefers-reduced-motion":
            return profile.reducedMotion ? .yes : .no
        case "prefers-contrast":
            return profile.contrast == .increased ? .yes : .no
        case "prefers-reduced-transparency":
            return profile.reducedTransparency ? .yes : .no
        case "hover":
            return derivedHover(profile.input) == "hover" ? .yes : .no
        case "pointer":
            return derivedPointer(profile.input) != "none" ? .yes : .no
        case "spatial":
            return profile.spatial != nil ? .yes : .no
        case "width":
            guard let vp = viewport else { return .no }
            return vp.width > 0 ? .yes : .no
        case "height":
            guard let vp = viewport else { return .no }
            return vp.height > 0 ? .yes : .no
        case "color-gamut", "orientation", "target", "input", "h-size", "v-size", "dir", "os":
            return .yes
        default:
            return .unknown
        }
    }

    private static func evaluateExactFeature(
        _ name: String,
        value rawValue: String,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> KleeneBool {
        let val = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch name {
        case "prefers-color-scheme":
            switch val {
            case "light":
                return (profile.colorScheme == .light || profile.colorScheme == .system) ? .yes : .no
            case "dark":
                return profile.colorScheme == .dark ? .yes : .no
            default:
                return .no
            }

        case "prefers-reduced-motion":
            switch val {
            case "reduce":
                return profile.reducedMotion ? .yes : .no
            case "no-preference":
                return !profile.reducedMotion ? .yes : .no
            default:
                return .no
            }

        case "prefers-contrast":
            switch val {
            case "more", "high", "increased":
                return profile.contrast == .increased ? .yes : .no
            case "no-preference", "standard":
                return profile.contrast == .standard ? .yes : .no
            case "less":
                return .no
            default:
                return .no
            }

        case "prefers-reduced-transparency":
            switch val {
            case "reduce":
                return profile.reducedTransparency ? .yes : .no
            case "no-preference":
                return !profile.reducedTransparency ? .yes : .no
            default:
                return .no
            }

        case "orientation":
            let effective: FyreOrientation
            if let vp = viewport, vp.width > 0, vp.height > 0 {
                effective = vp.width > vp.height ? .landscape : .portrait
            } else {
                effective = profile.orientation
            }
            switch val {
            case "portrait":
                return effective == .portrait ? .yes : .no
            case "landscape":
                return effective == .landscape ? .yes : .no
            default:
                return .no
            }

        case "width":
            return compareDimension(viewport?.width, op: .equal, rawTarget: val)
        case "min-width":
            return compareDimension(viewport?.width, op: .greaterThanOrEqual, rawTarget: val)
        case "max-width":
            return compareDimension(viewport?.width, op: .lessThanOrEqual, rawTarget: val)

        case "height":
            return compareDimension(viewport?.height, op: .equal, rawTarget: val)
        case "min-height":
            return compareDimension(viewport?.height, op: .greaterThanOrEqual, rawTarget: val)
        case "max-height":
            return compareDimension(viewport?.height, op: .lessThanOrEqual, rawTarget: val)

        case "color-gamut":
            switch val {
            case "srgb":
                return .yes
            case "p3":
                return profile.displayGamut == .p3 ? .yes : .no
            case "rec2020":
                return .no
            default:
                return .no
            }

        case "hover":
            guard val == "hover" || val == "none" else { return .no }
            return derivedHover(profile.input) == val ? .yes : .no

        case "pointer":
            guard val == "fine" || val == "coarse" || val == "none" else { return .no }
            return derivedPointer(profile.input) == val ? .yes : .no

        case "target":
            return profile.target.rawValue.lowercased() == val ? .yes : .no

        case "input":
            return profile.input.rawValue.lowercased() == val ? .yes : .no

        case "h-size":
            return profile.horizontalSizeClass.rawValue.lowercased() == val ? .yes : .no

        case "v-size":
            return profile.verticalSizeClass.rawValue.lowercased() == val ? .yes : .no

        case "spatial":
            let actual = profile.spatial?.rawValue.lowercased() ?? "none"
            return actual == val ? .yes : .no

        case "dir":
            return profile.layoutDirection.rawValue.lowercased() == val ? .yes : .no

        case "os":
            return compareOSVersion(profile.osVersion, op: .equal, rawTarget: val)
        case "min-os":
            return compareOSVersion(profile.osVersion, op: .greaterThanOrEqual, rawTarget: val)
        case "max-os":
            return compareOSVersion(profile.osVersion, op: .lessThanOrEqual, rawTarget: val)

        default:
            return .unknown
        }
    }

    private static func evaluateRangeFeature(
        _ name: String,
        comparisons: [VSSMediaRangeComparison],
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics?
    ) -> KleeneBool {
        guard !comparisons.isEmpty else { return .unknown }
        switch name {
        case "width":
            for cmp in comparisons {
                let r = compareDimension(viewport?.width, op: cmp.op, rawTarget: cmp.value)
                if r != .yes { return r }
            }
            return .yes

        case "height":
            for cmp in comparisons {
                let r = compareDimension(viewport?.height, op: cmp.op, rawTarget: cmp.value)
                if r != .yes { return r }
            }
            return .yes

        case "os":
            for cmp in comparisons {
                let r = compareOSVersion(profile.osVersion, op: cmp.op, rawTarget: cmp.value)
                if r != .yes { return r }
            }
            return .yes

        default:
            return .unknown
        }
    }

    private static func derivedHover(_ input: FyreInputModality) -> String {
        switch input {
        case .pointer, .gaze:
            return "hover"
        case .touch, .focus, .crown:
            return "none"
        }
    }

    private static func derivedPointer(_ input: FyreInputModality) -> String {
        switch input {
        case .pointer:
            return "fine"
        case .touch, .gaze, .crown:
            return "coarse"
        case .focus:
            return "none"
        }
    }

    private static func compareDimension(
        _ actual: Double?,
        op: VSSComparisonOp,
        rawTarget: String
    ) -> KleeneBool {
        guard let target = parseMediaLengthPoints(rawTarget) else {
            return .unknown
        }
        guard let actual, actual.isFinite else {
            return .no
        }
        let matched: Bool
        switch op {
        case .lessThan: matched = actual < target
        case .lessThanOrEqual: matched = actual <= target
        case .greaterThan: matched = actual > target
        case .greaterThanOrEqual: matched = actual >= target
        case .equal: matched = abs(actual - target) < 0.0001
        }
        return matched ? .yes : .no
    }

    private static func parseMediaLengthPoints(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }

        let units: [(String, Double)] = [
            ("px", 1.0),
            ("pt", 1.0),
            ("dp", 1.0),
            ("rem", 16.0),
            ("em", 16.0),
        ]
        for (suffix, multiplier) in units {
            if s.hasSuffix(suffix) {
                let numPart = String(s.dropLast(suffix.count))
                guard let v = parseFiniteDecimal(numPart) else { return nil }
                return v * multiplier
            }
        }
        return parseFiniteDecimal(s)
    }

    private static func compareOSVersion(
        _ actualRaw: String,
        op: VSSComparisonOp,
        rawTarget: String
    ) -> KleeneBool {
        guard let actual = parseVersionComponents(actualRaw),
              let target = parseVersionComponents(rawTarget)
        else {
            return .unknown
        }
        let cmp = compareVersionArrays(actual, target)
        let matched: Bool
        switch op {
        case .lessThan: matched = cmp < 0
        case .lessThanOrEqual: matched = cmp <= 0
        case .greaterThan: matched = cmp > 0
        case .greaterThanOrEqual: matched = cmp >= 0
        case .equal: matched = cmp == 0
        }
        return matched ? .yes : .no
    }

    private static func parseVersionComponents(_ raw: String) -> [Int]? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var nums: [Int] = []
        nums.reserveCapacity(parts.count)
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                  let n = Int(part)
            else {
                return nil
            }
            nums.append(n)
        }
        return nums
    }

    private static func compareVersionArrays(_ lhs: [Int], _ rhs: [Int]) -> Int {
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a < b { return -1 }
            if a > b { return 1 }
        }
        return 0
    }

    fileprivate static func parseFiniteDecimal(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let unsigned = (trimmed.first == "+" || trimmed.first == "-") ? trimmed.dropFirst() : trimmed[...]
        guard !unsigned.isEmpty else { return nil }
        if unsigned.hasPrefix("0x") || unsigned.hasPrefix("0X") { return nil }
        guard let first = unsigned.first, (first >= "0" && first <= "9") || first == "." else {
            return nil
        }
        guard let value = Double(trimmed), value.isFinite else { return nil }
        return value
    }
}

// MARK: - Compiled Stylesheet Representation

/// Source input passed to ``LocalVSSEngine/compile(sources:activeDialect:importLoader:)``.
public struct VSSStylesheetSource: Sendable, Equatable {
    public let vss: String
    public let url: URL?
    public let contentType: String?

    public init(vss: String, url: URL? = nil, contentType: String? = nil) {
        self.vss = vss
        self.url = url
        self.contentType = contentType
    }
}

/// Result returned by an `@import` loader callback during compilation.
public enum VSSImportLoadResult: Sendable, Equatable {
    case loaded(vss: String, contentType: String?)
    case failed(message: String)
    case notFound
}

public struct VSSCompiledRule: Sendable, Equatable {
    public let ruleID: Int
    public let selectors: [VSSComplexSelector]
    public let customProperties: [VSSCustomPropertyDeclaration]
    public let statements: [VSSRuleStatement]
    public let layerRank: Int
    public let sourceOrder: Int
    public let mediaGuards: [VSSMediaQueryList]
    public let supportsGuards: [VSSSupportsCondition]
}

public struct VSSGuardedFontFace: Sendable, Equatable {
    public let payload: FyreFontFacePayload
    public let mediaGuards: [VSSMediaQueryList]
    public let supportsGuards: [VSSSupportsCondition]
}

/// Immutable, `Sendable`, cascade-layer-resolved stylesheet bundle ready for repeated
/// iterative evaluations on live DOM trees.
public struct VSSCompiledStylesheetSet: Sendable, Equatable {
    public let rules: [VSSCompiledRule]
    public let fontFaces: [VSSGuardedFontFace]
    public let diagnostics: [VSSDiagnostic]
    public let activeDialect: String

    public static let empty = VSSCompiledStylesheetSet(
        rules: [],
        fontFaces: [],
        diagnostics: [],
        activeDialect: "swiftui"
    )

    public init(
        rules: [VSSCompiledRule],
        fontFaces: [VSSGuardedFontFace],
        diagnostics: [VSSDiagnostic],
        activeDialect: String = "swiftui"
    ) {
        self.rules = rules
        self.fontFaces = fontFaces
        self.diagnostics = diagnostics
        self.activeDialect = activeDialect
    }
}

// MARK: - Resolution & Interned Diff Outputs

/// Resolved VSS modifier statement list for a single DOM node.
public struct VSSResolvedNodeStyle: Sendable, Equatable {
    public let nodeID: FyreNodeID
    public let statements: [String]?

    public init(nodeID: FyreNodeID, statements: [String]?) {
        self.nodeID = nodeID
        self.statements = statements
    }
}

/// Complete result of a VSS cascade pass over a document tree.
public struct VSSResolutionResult: Sendable, Equatable {
    public let resolvedStyles: [VSSResolvedNodeStyle]
    public let activeFontFaces: [FyreFontFacePayload]
    public let diagnostics: [VSSDiagnostic]

    public var statementsByNodeID: [FyreNodeID: [String]?] {
        var map: [FyreNodeID: [String]?] = [:]
        map.reserveCapacity(resolvedStyles.count)
        for entry in resolvedStyles {
            map[entry.nodeID] = entry.statements
        }
        return map
    }
}

/// Minimal interned diff payload ready for an atomic ``RenderCommit`` (§12.1).
public struct VSSInternedStyleDiff: Sendable, Equatable {
    public let styleTable: [String]
    public let ops: [RenderOp]

    public var isEmpty: Bool { ops.isEmpty }

    public init(styleTable: [String], ops: [RenderOp]) {
        self.styleTable = styleTable
        self.ops = ops
    }
}

// MARK: - Framework-Agnostic VSS 1.0 Core Engine

/// Iterative, framework-agnostic VSS 1.0 Core compiler, selector matcher, cascade engine,
/// `var()`/`attr()` resolver, and interned diff builder.
public enum LocalVSSEngine {
    private static let nonRenderableMetadataTags: Set<String> = [
        "head", "link", "meta", "title", "script", "style",
    ]

    /// Checks whether a stylesheet `Content-Type` or `<link type>` / `<style type>` matches
    /// the active dialect (`text/<dialect>+vss`) or generic `text/vss` (§3.1, §3.2).
    public static func isContentTypeCompatible(
        _ rawContentType: String?,
        activeDialect: String = "swiftui"
    ) -> Bool {
        guard let rawContentType else { return true }
        let mediaType: String
        if let semi = rawContentType.firstIndex(of: ";") {
            mediaType = rawContentType[..<semi].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        } else {
            mediaType = rawContentType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        if mediaType.isEmpty || mediaType == "text/vss" {
            return true
        }
        return mediaType == "text/\(activeDialect.lowercased())+vss"
    }

    // MARK: - Stylesheet Compilation & @import / @layer Resolution

    /// Compiles one or more ordered stylesheets (expanding `@import` chains up to depth 8 with
    /// cycle detection, filtering incompatible `+vss` dialects, and resolving CSS Cascade 5 `@layer` ranks).
    public static func compile(
        sources: [VSSStylesheetSource],
        activeDialect: String = "swiftui",
        importLoader: ((URL) -> VSSImportLoadResult)? = nil
    ) -> VSSCompiledStylesheetSet {
        var compiler = StylesheetCompiler(
            activeDialect: activeDialect.lowercased(),
            importLoader: importLoader
        )
        for source in sources {
            compiler.processSource(
                vss: source.vss,
                url: source.url,
                contentType: source.contentType,
                layerPath: [],
                mediaGuards: [],
                supportsGuards: [],
                importDepth: 0,
                activeImportStack: source.url.map { [normalizedImportKey($0)] } ?? []
            )
        }
        return compiler.finalize()
    }

    private static func normalizedImportKey(_ url: URL) -> String {
        url.standardized.absoluteString
    }

    private struct LayerTreeNode {
        var name: String
        var childIndices: [Int] = []
        var childByName: [String: Int] = [:]
    }

    private struct PendingRule {
        let selectors: [VSSComplexSelector]
        let customProperties: [VSSCustomPropertyDeclaration]
        let statements: [VSSRuleStatement]
        let layerNodeIndex: Int
        let sourceOrder: Int
        let mediaGuards: [VSSMediaQueryList]
        let supportsGuards: [VSSSupportsCondition]
    }

    private struct StylesheetCompiler {
        let activeDialect: String
        let importLoader: ((URL) -> VSSImportLoadResult)?
        // Node 0 is the root (unlayered) layer tree node.
        var layerNodes: [LayerTreeNode] = [LayerTreeNode(name: "")]
        var nextAnonymousLayerID: Int = 1
        var nextSourceOrder: Int = 0
        var pendingRules: [PendingRule] = []
        var fontFaces: [VSSGuardedFontFace] = []
        var diagnostics: [VSSDiagnostic] = []

        mutating func registerLayerPath(_ path: [String], under parentNodeIndex: Int) -> Int {
            var current = parentNodeIndex
            for segment in path {
                if let existing = layerNodes[current].childByName[segment] {
                    current = existing
                } else {
                    let newIdx = layerNodes.count
                    layerNodes.append(LayerTreeNode(name: segment))
                    layerNodes[current].childByName[segment] = newIdx
                    layerNodes[current].childIndices.append(newIdx)
                    current = newIdx
                }
            }
            return current
        }

        mutating func registerAnonymousLayer(under parentNodeIndex: Int) -> Int {
            let uniqueName = "$anon#\(nextAnonymousLayerID)"
            nextAnonymousLayerID += 1
            let newIdx = layerNodes.count
            layerNodes.append(LayerTreeNode(name: uniqueName))
            layerNodes[parentNodeIndex].childByName[uniqueName] = newIdx
            layerNodes[parentNodeIndex].childIndices.append(newIdx)
            return newIdx
        }

        mutating func processSource(
            vss: String,
            url: URL?,
            contentType: String?,
            layerPath: [String],
            mediaGuards: [VSSMediaQueryList],
            supportsGuards: [VSSSupportsCondition],
            importDepth: Int,
            activeImportStack: Set<String>
        ) {
            let baseLayerIdx = registerLayerPath(layerPath, under: 0)
            processSource(
                vss: vss,
                url: url,
                contentType: contentType,
                layerNodeIndex: baseLayerIdx,
                mediaGuards: mediaGuards,
                supportsGuards: supportsGuards,
                importDepth: importDepth,
                activeImportStack: activeImportStack
            )
        }

        mutating func processSource(
            vss: String,
            url: URL?,
            contentType: String?,
            layerNodeIndex: Int,
            mediaGuards: [VSSMediaQueryList],
            supportsGuards: [VSSSupportsCondition],
            importDepth: Int,
            activeImportStack: Set<String>
        ) {
            if !LocalVSSEngine.isContentTypeCompatible(contentType, activeDialect: activeDialect) {
                diagnostics.append(
                    VSSDiagnostic(
                        severity: .info,
                        message: "Skipped VSS stylesheet with foreign dialect Content-Type '\(contentType ?? "")' (active dialect: '\(activeDialect)')."
                    )
                )
                return
            }

            let parsed = LocalVSSParser.parse(vss, baseURL: url)
            diagnostics.append(contentsOf: parsed.diagnostics)
            processItems(
                parsed.items,
                layerNodeIndex: layerNodeIndex,
                mediaGuards: mediaGuards,
                supportsGuards: supportsGuards,
                importDepth: importDepth,
                activeImportStack: activeImportStack
            )
        }

        private mutating func processItems(
            _ items: [VSSStylesheetItem],
            layerNodeIndex: Int,
            mediaGuards: [VSSMediaQueryList],
            supportsGuards: [VSSSupportsCondition],
            importDepth: Int,
            activeImportStack: Set<String>
        ) {
            struct Frame {
                let items: [VSSStylesheetItem]
                var cursor: Int
                let layerNodeIndex: Int
                let mediaGuards: [VSSMediaQueryList]
                let supportsGuards: [VSSSupportsCondition]
            }

            var stack: [Frame] = [
                Frame(
                    items: items,
                    cursor: 0,
                    layerNodeIndex: layerNodeIndex,
                    mediaGuards: mediaGuards,
                    supportsGuards: supportsGuards
                ),
            ]

            while !stack.isEmpty {
                let topIdx = stack.count - 1
                if stack[topIdx].cursor >= stack[topIdx].items.count {
                    stack.removeLast()
                    continue
                }

                let item = stack[topIdx].items[stack[topIdx].cursor]
                stack[topIdx].cursor += 1
                let curLayer = stack[topIdx].layerNodeIndex
                let curMedia = stack[topIdx].mediaGuards
                let curSupports = stack[topIdx].supportsGuards

                switch item {
                case let .layerStatement(paths):
                    for path in paths {
                        _ = registerLayerPath(path, under: curLayer)
                    }

                case let .layerBlock(target, nestedItems):
                    let childLayer: Int
                    switch target {
                    case let .named(path):
                        childLayer = registerLayerPath(path, under: curLayer)
                    case .anonymous:
                        childLayer = registerAnonymousLayer(under: curLayer)
                    }
                    stack.append(
                        Frame(
                            items: nestedItems,
                            cursor: 0,
                            layerNodeIndex: childLayer,
                            mediaGuards: curMedia,
                            supportsGuards: curSupports
                        )
                    )

                case let .mediaBlock(query, nestedItems):
                    var nextMedia = curMedia
                    nextMedia.append(query)
                    stack.append(
                        Frame(
                            items: nestedItems,
                            cursor: 0,
                            layerNodeIndex: curLayer,
                            mediaGuards: nextMedia,
                            supportsGuards: curSupports
                        )
                    )

                case let .supportsBlock(condition, nestedItems):
                    var nextSupports = curSupports
                    nextSupports.append(condition)
                    stack.append(
                        Frame(
                            items: nestedItems,
                            cursor: 0,
                            layerNodeIndex: curLayer,
                            mediaGuards: curMedia,
                            supportsGuards: nextSupports
                        )
                    )

                case let .fontFace(payload):
                    fontFaces.append(
                        VSSGuardedFontFace(
                            payload: payload,
                            mediaGuards: curMedia,
                            supportsGuards: curSupports
                        )
                    )

                case let .styleRule(rule):
                    let order = nextSourceOrder
                    nextSourceOrder += 1
                    pendingRules.append(
                        PendingRule(
                            selectors: rule.selectors,
                            customProperties: rule.customProperties,
                            statements: rule.statements,
                            layerNodeIndex: curLayer,
                            sourceOrder: order,
                            mediaGuards: curMedia,
                            supportsGuards: curSupports
                        )
                    )

                case let .importRule(imp):
                    guard let resolvedURL = imp.resolvedURL else {
                        diagnostics.append(
                            VSSDiagnostic(message: "Skipped @import with invalid URL '\(imp.rawURL)'.")
                        )
                        continue
                    }

                    // Register the declared import layer upfront even if fetch fails (matching CSS Cascade 5).
                    let importLayerIdx: Int
                    switch imp.layer {
                    case let .named(path)?:
                        importLayerIdx = registerLayerPath(path, under: curLayer)
                    case .anonymous?:
                        importLayerIdx = registerAnonymousLayer(under: curLayer)
                    case nil:
                        importLayerIdx = curLayer
                    }

                    guard importDepth < LocalVSSLimits.maxImportDepth else {
                        diagnostics.append(
                            VSSDiagnostic(
                                message: "Exceeded maximum @import depth (\(LocalVSSLimits.maxImportDepth)) importing '\(resolvedURL.absoluteString)'."
                            )
                        )
                        continue
                    }

                    let importKey = LocalVSSEngine.normalizedImportKey(resolvedURL)
                    guard !activeImportStack.contains(importKey) else {
                        diagnostics.append(
                            VSSDiagnostic(
                                message: "Detected @import cycle involving '\(resolvedURL.absoluteString)'; skipping."
                            )
                        )
                        continue
                    }

                    guard let importLoader else {
                        continue
                    }

                    switch importLoader(resolvedURL) {
                    case let .loaded(importedVSS, importedContentType):
                        var nextMedia = curMedia
                        if let mq = imp.mediaQuery {
                            nextMedia.append(mq)
                        }
                        var nextSupports = curSupports
                        if let sc = imp.supportsCondition {
                            nextSupports.append(sc)
                        }
                        var nextStack = activeImportStack
                        nextStack.insert(importKey)
                        processSource(
                            vss: importedVSS,
                            url: resolvedURL,
                            contentType: importedContentType,
                            layerNodeIndex: importLayerIdx,
                            mediaGuards: nextMedia,
                            supportsGuards: nextSupports,
                            importDepth: importDepth + 1,
                            activeImportStack: nextStack
                        )

                    case let .failed(message):
                        diagnostics.append(
                            VSSDiagnostic(
                                message: "Failed to load @import '\(resolvedURL.absoluteString)': \(message)"
                            )
                        )

                    case .notFound:
                        break
                    }
                }
            }
        }

        func finalize() -> VSSCompiledStylesheetSet {
            // Iterative post-order traversal of the layer tree assigns exact CSS Cascade 5 ranks:
            // sublayers rank lower than their parent layer, and root (unlayered, index 0) ranks highest!
            var rankByNode = [Int](repeating: 0, count: layerNodes.count)
            var nextRank = 0
            var stack: [(nodeIdx: Int, expanded: Bool)] = [(0, false)]

            while let (nodeIdx, expanded) = stack.popLast() {
                if expanded {
                    rankByNode[nodeIdx] = nextRank
                    nextRank += 1
                } else {
                    stack.append((nodeIdx, true))
                    for childIdx in layerNodes[nodeIdx].childIndices.reversed() {
                        stack.append((childIdx, false))
                    }
                }
            }

            let compiledRules: [VSSCompiledRule] = pendingRules.enumerated().map { idx, pending in
                VSSCompiledRule(
                    ruleID: idx,
                    selectors: pending.selectors,
                    customProperties: pending.customProperties,
                    statements: pending.statements,
                    layerRank: rankByNode[pending.layerNodeIndex],
                    sourceOrder: pending.sourceOrder,
                    mediaGuards: pending.mediaGuards,
                    supportsGuards: pending.supportsGuards
                )
            }

            return VSSCompiledStylesheetSet(
                rules: compiledRules,
                fontFaces: fontFaces,
                diagnostics: diagnostics,
                activeDialect: activeDialect
            )
        }
    }

    // MARK: - Iterative Two-Phase Cascade Resolution

    /// Resolves VSS styles iteratively across `root` (safe on 2,000+ depth trees with zero stack overflow).
    public static func resolve(
        root: FyreSubtreeNode,
        compiled: VSSCompiledStylesheetSet,
        profile: FyreClientProfile,
        viewport: FyreViewportMetrics? = nil,
        capabilities: FyreDialectCapabilities? = nil,
        supportsCache: VSSSupportsCache = VSSSupportsCache()
    ) -> VSSResolutionResult {
        // 1. Evaluate @media and @supports guards once per rule and per @font-face.
        var activeRules: [VSSCompiledRule] = []
        activeRules.reserveCapacity(compiled.rules.count)
        for rule in compiled.rules {
            var active = true
            for mq in rule.mediaGuards {
                if !VSSMediaEvaluator.evaluate(mq, profile: profile, viewport: viewport) {
                    active = false
                    break
                }
            }
            if !active { continue }
            for sc in rule.supportsGuards {
                if !supportsCache.evaluate(sc, capabilities: capabilities) {
                    active = false
                    break
                }
            }
            if active {
                activeRules.append(rule)
            }
        }

        var activeFontFaces: [FyreFontFacePayload] = []
        var seenFontDescriptors: Set<FyreFontFaceDescriptor> = []
        for guarded in compiled.fontFaces {
            var active = true
            for mq in guarded.mediaGuards {
                if !VSSMediaEvaluator.evaluate(mq, profile: profile, viewport: viewport) {
                    active = false
                    break
                }
            }
            if !active { continue }
            for sc in guarded.supportsGuards {
                if !supportsCache.evaluate(sc, capabilities: capabilities) {
                    active = false
                    break
                }
            }
            if active && seenFontDescriptors.insert(guarded.payload.descriptor).inserted {
                activeFontFaces.append(guarded.payload)
            }
        }

        // 2. Build rightmost-selector index over active rules.
        let ruleIndex = ActiveRuleIndex(rules: activeRules)

        // 3. Flatten DOM tree iteratively in pre-order (parent index ALWAYS < child index).
        var flatNodes = flattenTreeIteratively(root)

        // 4. Bottom-up pass: propagate `:focus-within` (`hasFocusedDescendant`) in O(N).
        for idx in (0..<flatNodes.count).reversed() {
            guard !flatNodes[idx].inInertSubtree else { continue }
            if flatNodes[idx].interactionStates.contains(.focus) || flatNodes[idx].hasFocusedDescendant {
                if let parentIdx = flatNodes[idx].parentIndex {
                    flatNodes[parentIdx].hasFocusedDescendant = true
                }
            }
        }

        // 5. Top-down pass: Phase 1 (--* inheritance + last-writer-wins) & Phase 2 (ordered modifiers + reset + var/attr + inline).
        var customPropsByIndex = [[String: String]](repeating: [:], count: flatNodes.count)
        var resolvedStyles: [VSSResolvedNodeStyle] = []
        resolvedStyles.reserveCapacity(flatNodes.count)
        var diagnostics: [VSSDiagnostic] = []

        var matchedSpecByRule: [Int: VSSSpecificity] = [:]
        var matchedRuleOrder: [(ruleIdx: Int, specificity: VSSSpecificity)] = []

        for idx in 0..<flatNodes.count {
            let node = flatNodes[idx]
            var customProps = node.parentIndex.map { customPropsByIndex[$0] } ?? [:]

            guard node.kind == .element, !node.inInertSubtree else {
                customPropsByIndex[idx] = customProps
                resolvedStyles.append(VSSResolvedNodeStyle(nodeID: node.id, statements: nil))
                continue
            }

            // Collect candidate selector refs via rightmost-selector index.
            matchedSpecByRule.removeAll(keepingCapacity: true)
            matchedRuleOrder.removeAll(keepingCapacity: true)

            let matchCandidate: (IndexedSelectorRef) -> Void = { ref in
                let selector = activeRules[ref.ruleIdx].selectors[ref.selectorIdx]
                if let existing = matchedSpecByRule[ref.ruleIdx], existing >= selector.specificity {
                    return
                }
                if matchesComplexSelector(selector, at: idx, in: flatNodes) {
                    matchedSpecByRule[ref.ruleIdx] = selector.specificity
                }
            }

            if let idAttr = node.idAttr, let bucket = ruleIndex.byID[idAttr] {
                for ref in bucket { matchCandidate(ref) }
            }
            for cls in node.classTokens {
                if let bucket = ruleIndex.byClass[cls] {
                    for ref in bucket { matchCandidate(ref) }
                }
            }
            if let bucket = ruleIndex.byTag[node.tagName] {
                for ref in bucket { matchCandidate(ref) }
            }
            if let slotAttr = node.slotAttr, let bucket = ruleIndex.bySlot[slotAttr] {
                for ref in bucket { matchCandidate(ref) }
            }
            for ref in ruleIndex.universal {
                matchCandidate(ref)
            }

            if !matchedSpecByRule.isEmpty {
                matchedRuleOrder.reserveCapacity(matchedSpecByRule.count)
                for (ruleIdx, spec) in matchedSpecByRule {
                    matchedRuleOrder.append((ruleIdx, spec))
                }
                matchedRuleOrder.sort { lhs, rhs in
                    let r1 = activeRules[lhs.ruleIdx]
                    let r2 = activeRules[rhs.ruleIdx]
                    if r1.layerRank != r2.layerRank {
                        return r1.layerRank < r2.layerRank
                    }
                    if lhs.specificity != rhs.specificity {
                        return lhs.specificity < rhs.specificity
                    }
                    return r1.sourceOrder < r2.sourceOrder
                }
            }

            // Parse inline `style="..."` if present.
            let inlineParsed: (
                customProperties: [VSSCustomPropertyDeclaration],
                statements: [VSSRuleStatement],
                diagnostics: [VSSDiagnostic]
            )?
            if let rawStyle = node.attributes["style"], !rawStyle.isEmpty {
                let parsed = LocalVSSParser.parseInlineStyle(rawStyle)
                if !parsed.diagnostics.isEmpty {
                    diagnostics.append(contentsOf: parsed.diagnostics)
                }
                inlineParsed = parsed
            } else {
                inlineParsed = nil
            }

            // Phase 1: Custom properties (ascending cascade order, inline last, last-writer-wins).
            for (ruleIdx, _) in matchedRuleOrder {
                for decl in activeRules[ruleIdx].customProperties {
                    customProps[decl.name] = decl.value
                }
            }
            if let inlineParsed {
                for decl in inlineParsed.customProperties {
                    customProps[decl.name] = decl.value
                }
            }
            customPropsByIndex[idx] = customProps

            // Phase 2: Ordered modifier statements + `reset;` + `var()`/`attr()` + inline folding.
            var resolvedModifiers: [String] = []
            for (ruleIdx, _) in matchedRuleOrder {
                for stmt in activeRules[ruleIdx].statements {
                    switch stmt {
                    case .reset:
                        resolvedModifiers.removeAll(keepingCapacity: true)
                    case let .modifier(rawStatement):
                        if let expanded = expandStatement(
                            rawStatement,
                            customProperties: customProps,
                            node: node,
                            diagnostics: &diagnostics
                        ) {
                            resolvedModifiers.append(expanded)
                        }
                    }
                }
            }

            if let inlineParsed {
                for stmt in inlineParsed.statements {
                    switch stmt {
                    case .reset:
                        resolvedModifiers.removeAll(keepingCapacity: true)
                    case let .modifier(rawStatement):
                        if let expanded = expandStatement(
                            rawStatement,
                            customProperties: customProps,
                            node: node,
                            diagnostics: &diagnostics
                        ) {
                            resolvedModifiers.append(expanded)
                        }
                    }
                }
            }

            resolvedStyles.append(
                VSSResolvedNodeStyle(nodeID: node.id, statements: resolvedModifiers)
            )
        }

        return VSSResolutionResult(
            resolvedStyles: resolvedStyles,
            activeFontFaces: activeFontFaces,
            diagnostics: diagnostics
        )
    }

    /// Iteratively rebuilds `root` with `resolvedStyleStatements` attached to each node (zero recursion).
    public static func attachResolvedStyles(
        _ root: FyreSubtreeNode,
        resolvedByNodeID: [FyreNodeID: [String]?]
    ) -> FyreSubtreeNode {
        var stack: [(FyreSubtreeNode, Bool)] = [(root, false)]
        var results: [FyreSubtreeNode] = []

        while let (node, expanded) = stack.popLast() {
            if !expanded {
                stack.append((node, true))
                for child in node.children.reversed() {
                    stack.append((child, false))
                }
            } else {
                let count = node.children.count
                let rebuiltChildren: [FyreSubtreeNode]
                if count == 0 {
                    rebuiltChildren = []
                } else {
                    let start = results.count - count
                    rebuiltChildren = Array(results[start...])
                    results.removeLast(count)
                }
                let attachedStatements = resolvedByNodeID[node.id] ?? nil
                results.append(
                    FyreSubtreeNode(
                        id: node.id,
                        kind: node.kind,
                        tagName: node.tagName,
                        textValue: node.textValue,
                        attributes: node.attributes,
                        controlState: node.controlState,
                        interactionStates: node.interactionStates,
                        resolvedStyleStatements: attachedStatements,
                        children: rebuiltChildren
                    )
                )
            }
        }

        return results.last ?? root
    }

    /// Builds a minimal interned `(styleTable, ops)` diff comparing previous vs. current
    /// per-node `resolvedStyleStatements`, emitting `.setInternedStyles` ONLY for changed nodes (§12.1).
    public static func buildInternedStyleDiff(
        previous: [FyreNodeID: [String]?],
        current: [VSSResolvedNodeStyle]
    ) -> VSSInternedStyleDiff {
        var styleTable: [String] = []
        var indexByStatement: [String: Int] = [:]
        var ops: [RenderOp] = []

        for entry in current {
            let prev: [String]? = previous[entry.nodeID] ?? nil
            guard prev != entry.statements else {
                continue
            }
            if let statements = entry.statements {
                var indices: [Int] = []
                indices.reserveCapacity(statements.count)
                for stmt in statements {
                    if let existingIdx = indexByStatement[stmt] {
                        indices.append(existingIdx)
                    } else {
                        let newIdx = styleTable.count
                        styleTable.append(stmt)
                        indexByStatement[stmt] = newIdx
                        indices.append(newIdx)
                    }
                }
                ops.append(.setInternedStyles(nodeID: entry.nodeID, indices: indices))
            } else {
                ops.append(.setResolvedStyles(nodeID: entry.nodeID, statements: nil))
            }
        }

        return VSSInternedStyleDiff(styleTable: styleTable, ops: ops)
    }

    // MARK: - Flat Arena DOM Tree Construction (Zero Recursion)

    private struct FlatNode {
        let id: FyreNodeID
        let kind: FyreNodeKind
        let tagName: String
        let attributes: [String: String]
        let controlState: FyreControlState
        let interactionStates: FyreInteractionStates
        let parentIndex: Int?
        var childIndices: [Int]
        var elementChildIndices: [Int]
        var prevElementSibling: Int?
        var nextElementSibling: Int?
        var elementChildPosition: Int
        var parentElementChildCount: Int
        let classTokens: [String]
        let idAttr: String?
        let slotAttr: String?
        let isEmptyElement: Bool
        let inInertSubtree: Bool
        var hasFocusedDescendant: Bool
    }

    private static func flattenTreeIteratively(_ root: FyreSubtreeNode) -> [FlatNode] {
        var flat: [FlatNode] = []
        var seenIDs: Set<FyreNodeID> = []
        var stack: [(node: FyreSubtreeNode, parentIdx: Int?, parentInert: Bool)] = [(root, nil, false)]

        while let (node, parentIdx, parentInert) = stack.popLast() {
            guard seenIDs.insert(node.id).inserted else {
                continue
            }
            let myIdx = flat.count
            let isMetadata = (node.kind == .element && nonRenderableMetadataTags.contains(node.tagName.lowercased()))
            let isInert = parentInert || node.kind == .template || isMetadata

            let classTokens: [String]
            if let rawClass = node.attributes["class"], !rawClass.isEmpty {
                classTokens = rawClass.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            } else {
                classTokens = []
            }

            let idAttr = node.attributes["id"].flatMap { $0.isEmpty ? nil : $0 }
            let slotAttr = node.attributes["template"].flatMap { $0.isEmpty ? nil : $0 }

            let isEmptyEl: Bool
            if node.kind == .element {
                isEmptyEl = node.children.allSatisfy { child in
                    child.kind == .comment || (child.kind == .text && child.textValue.isEmpty)
                }
            } else {
                isEmptyEl = false
            }

            flat.append(
                FlatNode(
                    id: node.id,
                    kind: node.kind,
                    tagName: node.tagName,
                    attributes: node.attributes,
                    controlState: node.controlState,
                    interactionStates: node.interactionStates,
                    parentIndex: parentIdx,
                    childIndices: [],
                    elementChildIndices: [],
                    prevElementSibling: nil,
                    nextElementSibling: nil,
                    elementChildPosition: 0,
                    parentElementChildCount: 0,
                    classTokens: classTokens,
                    idAttr: idAttr,
                    slotAttr: slotAttr,
                    isEmptyElement: isEmptyEl,
                    inInertSubtree: isInert,
                    hasFocusedDescendant: false
                )
            )

            if let parentIdx {
                flat[parentIdx].childIndices.append(myIdx)
                if node.kind == .element {
                    if let lastElemChild = flat[parentIdx].elementChildIndices.last {
                        flat[lastElemChild].nextElementSibling = myIdx
                        flat[myIdx].prevElementSibling = lastElemChild
                    }
                    flat[parentIdx].elementChildIndices.append(myIdx)
                }
            }

            // Push in reverse so children are popped in document pre-order.
            for child in node.children.reversed() {
                stack.append((child, myIdx, isInert))
            }
        }

        // Populate 1-based element-child positions and sibling counts in one linear pass.
        for idx in 0..<flat.count {
            let elemChildren = flat[idx].elementChildIndices
            guard flat[idx].kind == .element, !elemChildren.isEmpty else { continue }
            let total = elemChildren.count
            for (offset, childIdx) in elemChildren.enumerated() {
                flat[childIdx].elementChildPosition = offset + 1
                flat[childIdx].parentElementChildCount = total
            }
        }

        return flat
    }

    // MARK: - Rightmost-Selector Rule Indexing

    private struct IndexedSelectorRef {
        let ruleIdx: Int
        let selectorIdx: Int
    }

    private enum IndexKey: Hashable {
        case id(String)
        case className(String)
        case tag(String)
        case slot(String)
        case universal
    }

    private struct ActiveRuleIndex {
        var byID: [String: [IndexedSelectorRef]] = [:]
        var byClass: [String: [IndexedSelectorRef]] = [:]
        var byTag: [String: [IndexedSelectorRef]] = [:]
        var bySlot: [String: [IndexedSelectorRef]] = [:]
        var universal: [IndexedSelectorRef] = []

        init(rules: [VSSCompiledRule]) {
            for (ruleIdx, rule) in rules.enumerated() {
                for (selIdx, selector) in rule.selectors.enumerated() {
                    let ref = IndexedSelectorRef(ruleIdx: ruleIdx, selectorIdx: selIdx)
                    let keys = Self.extractKeys(for: selector.rightmostCompound, depth: 0)
                    for key in keys {
                        switch key {
                        case let .id(v): byID[v, default: []].append(ref)
                        case let .className(v): byClass[v, default: []].append(ref)
                        case let .tag(v): byTag[v, default: []].append(ref)
                        case let .slot(v): bySlot[v, default: []].append(ref)
                        case .universal: universal.append(ref)
                        }
                    }
                }
            }
        }

        private static func extractKeys(for compound: VSSCompoundSelector, depth: Int) -> Set<IndexKey> {
            if case let .slot(slotName) = compound.pseudoElement {
                return [.slot(slotName)]
            }
            for simple in compound.simples {
                if case let .id(v) = simple { return [.id(v)] }
            }
            for simple in compound.simples {
                if case let .className(v) = simple { return [.className(v)] }
            }
            for simple in compound.simples {
                if case let .type(v) = simple { return [.tag(v)] }
            }
            if depth < 4 {
                for simple in compound.simples {
                    if case let .pseudoClass(pc) = simple {
                        let branchList: [VSSComplexSelector]?
                        switch pc {
                        case let .isSelectors(list), let .whereSelectors(list):
                            branchList = list
                        default:
                            branchList = nil
                        }
                        if let list = branchList, !list.isEmpty {
                            var collected: Set<IndexKey> = []
                            var allSpecific = true
                            for branch in list {
                                let branchKeys = extractKeys(for: branch.rightmostCompound, depth: depth + 1)
                                if branchKeys.contains(.universal) || branchKeys.isEmpty {
                                    allSpecific = false
                                    break
                                }
                                collected.formUnion(branchKeys)
                                if collected.count > 16 {
                                    allSpecific = false
                                    break
                                }
                            }
                            if allSpecific && !collected.isEmpty {
                                return collected
                            }
                        }
                    }
                }
            }
            return [.universal]
        }
    }

    // MARK: - Iterative Selector Matching (§5)

    private static func matchesComplexSelector(
        _ selector: VSSComplexSelector,
        at targetIdx: Int,
        in flat: [FlatNode]
    ) -> Bool {
        let target = flat[targetIdx]
        guard target.kind == .element else { return false }

        // Handle optional `::slot(slotName)` on the rightmost compound selector (§5.2).
        let rightmost = selector.rightmostCompound
        let matchStartIdx: Int
        if case let .slot(slotName) = rightmost.pseudoElement {
            guard target.slotAttr == slotName else { return false }
            if rightmost.simples.isEmpty && selector.tail.isEmpty {
                return true
            }
            guard let hostIdx = target.parentIndex, flat[hostIdx].kind == .element else {
                return false
            }
            matchStartIdx = hostIdx
        } else {
            matchStartIdx = targetIdx
        }

        let partCount = selector.tail.count + 1
        func compoundAt(_ partIndex: Int) -> VSSCompoundSelector {
            partIndex == 0 ? selector.head : selector.tail[partIndex - 1].compound
        }
        func combinatorBefore(_ partIndex: Int) -> VSSCombinator {
            selector.tail[partIndex - 1].combinator
        }

        // Fast path for single compound selector (no combinators).
        if partCount == 1 {
            return matchesCompoundSimples(selector.head.simples, at: matchStartIdx, in: flat)
        }

        guard matchesCompoundSimples(compoundAt(partCount - 1).simples, at: matchStartIdx, in: flat) else {
            return false
        }

        // Iterative backtracking stack across combinators (zero DOM-depth recursion).
        var stack: [(nodeIdx: Int, partIdx: Int)] = [(matchStartIdx, partCount - 1)]
        var visited: Set<UInt64> = []

        while let (currentIdx, partIdx) = stack.popLast() {
            if partIdx == 0 {
                return true
            }

            let prevPartIdx = partIdx - 1
            let prevCompound = compoundAt(prevPartIdx)
            let combinator = combinatorBefore(partIdx)

            switch combinator {
            case .child:
                if let parentIdx = flat[currentIdx].parentIndex,
                   flat[parentIdx].kind == .element,
                   matchesCompoundSimples(prevCompound.simples, at: parentIdx, in: flat)
                {
                    if prevPartIdx == 0 { return true }
                    let key = (UInt64(parentIdx) << 16) | UInt64(prevPartIdx & 0xFFFF)
                    if visited.insert(key).inserted {
                        stack.append((parentIdx, prevPartIdx))
                    }
                }

            case .descendant:
                var anc = flat[currentIdx].parentIndex
                while let ancIdx = anc {
                    if flat[ancIdx].kind == .element,
                       matchesCompoundSimples(prevCompound.simples, at: ancIdx, in: flat)
                    {
                        if prevPartIdx == 0 { return true }
                        let key = (UInt64(ancIdx) << 16) | UInt64(prevPartIdx & 0xFFFF)
                        if visited.insert(key).inserted {
                            stack.append((ancIdx, prevPartIdx))
                        }
                    }
                    anc = flat[ancIdx].parentIndex
                }

            case .nextSibling:
                if let prevSib = flat[currentIdx].prevElementSibling,
                   matchesCompoundSimples(prevCompound.simples, at: prevSib, in: flat)
                {
                    if prevPartIdx == 0 { return true }
                    let key = (UInt64(prevSib) << 16) | UInt64(prevPartIdx & 0xFFFF)
                    if visited.insert(key).inserted {
                        stack.append((prevSib, prevPartIdx))
                    }
                }

            case .subsequentSibling:
                var sib = flat[currentIdx].prevElementSibling
                while let sibIdx = sib {
                    if matchesCompoundSimples(prevCompound.simples, at: sibIdx, in: flat) {
                        if prevPartIdx == 0 { return true }
                        let key = (UInt64(sibIdx) << 16) | UInt64(prevPartIdx & 0xFFFF)
                        if visited.insert(key).inserted {
                            stack.append((sibIdx, prevPartIdx))
                        }
                    }
                    sib = flat[sibIdx].prevElementSibling
                }
            }
        }

        return false
    }

    private static func matchesCompoundSimples(
        _ simples: [VSSSimpleSelector],
        at idx: Int,
        in flat: [FlatNode]
    ) -> Bool {
        let node = flat[idx]
        guard node.kind == .element else { return false }

        for simple in simples {
            switch simple {
            case .universal:
                continue

            case .nestingParent:
                // Unresolved `&` never matches directly.
                return false

            case let .type(tagName):
                if node.tagName != tagName { return false }

            case let .className(cls):
                if !node.classTokens.contains(cls) { return false }

            case let .id(idValue):
                if node.idAttr != idValue { return false }

            case let .attribute(name, op, value, sensitivity):
                if !matchesAttribute(
                    node.attributes,
                    name: name,
                    op: op,
                    expected: value,
                    sensitivity: sensitivity
                ) {
                    return false
                }

            case let .pseudoClass(pc):
                if !matchesPseudoClass(pc, at: idx, in: flat) {
                    return false
                }
            }
        }
        return true
    }

    private static func matchesAttribute(
        _ attributes: [String: String],
        name: String,
        op: VSSAttributeOperator,
        expected: String?,
        sensitivity: VSSAttributeCaseSensitivity
    ) -> Bool {
        // Exact case-sensitive attribute name lookup (§5.1).
        guard let rawActual = attributes[name] else { return false }
        if op == .exists { return true }
        guard let rawExpected = expected else { return false }

        let actual = sensitivity == .insensitive ? asciiLowercased(rawActual) : rawActual
        let target = sensitivity == .insensitive ? asciiLowercased(rawExpected) : rawExpected

        switch op {
        case .exists:
            return true
        case .equals:
            return actual == target
        case .includes:
            guard !target.isEmpty, !target.contains(where: { $0.isWhitespace }) else {
                return false
            }
            return actual.split(whereSeparator: { $0.isWhitespace }).contains(Substring(target))
        case .dashMatch:
            return actual == target || actual.hasPrefix(target + "-")
        case .prefix:
            guard !target.isEmpty else { return false }
            return actual.hasPrefix(target)
        case .suffix:
            guard !target.isEmpty else { return false }
            return actual.hasSuffix(target)
        case .substring:
            guard !target.isEmpty else { return false }
            return actual.contains(target)
        }
    }

    private static func matchesPseudoClass(
        _ pseudoClass: VSSPseudoClass,
        at idx: Int,
        in flat: [FlatNode]
    ) -> Bool {
        let node = flat[idx]
        switch pseudoClass {
        case .root:
            if let parentIdx = node.parentIndex {
                return flat[parentIdx].kind == .document
            }
            return true

        case .firstChild:
            return node.elementChildPosition == 1

        case .lastChild:
            return node.elementChildPosition > 0 && node.elementChildPosition == node.parentElementChildCount

        case .onlyChild:
            return node.elementChildPosition == 1 && node.parentElementChildCount == 1

        case let .nthChild(expr):
            if let ofList = expr.ofSelectors {
                guard let parentIdx = node.parentIndex, flat[parentIdx].kind == .element else {
                    return false
                }
                guard ofList.contains(where: { matchesComplexSelector($0, at: idx, in: flat) }) else {
                    return false
                }
                var count = 1
                var sib = node.prevElementSibling
                while let sibIdx = sib {
                    if ofList.contains(where: { matchesComplexSelector($0, at: sibIdx, in: flat) }) {
                        count += 1
                    }
                    sib = flat[sibIdx].prevElementSibling
                }
                return expr.matches(oneBasedIndex: count)
            }
            return expr.matches(oneBasedIndex: node.elementChildPosition)

        case let .nthLastChild(expr):
            if let ofList = expr.ofSelectors {
                guard let parentIdx = node.parentIndex, flat[parentIdx].kind == .element else {
                    return false
                }
                guard ofList.contains(where: { matchesComplexSelector($0, at: idx, in: flat) }) else {
                    return false
                }
                var count = 1
                var sib = node.nextElementSibling
                while let sibIdx = sib {
                    if ofList.contains(where: { matchesComplexSelector($0, at: sibIdx, in: flat) }) {
                        count += 1
                    }
                    sib = flat[sibIdx].nextElementSibling
                }
                return expr.matches(oneBasedIndex: count)
            }
            guard node.elementChildPosition > 0 else { return false }
            let fromEnd = node.parentElementChildCount - node.elementChildPosition + 1
            return expr.matches(oneBasedIndex: fromEnd)

        case .empty:
            return node.isEmptyElement

        case .hover:
            return node.interactionStates.contains(.hover)

        case .active:
            return node.interactionStates.contains(.active)

        case .focus:
            return node.interactionStates.contains(.focus)

        case .focusVisible:
            return node.interactionStates.contains(.focusVisible)

        case .focusWithin:
            return node.interactionStates.contains(.focus) || node.hasFocusedDescendant

        case .disabled:
            return isNodeDisabled(node)

        case .enabled:
            return !isNodeDisabled(node)

        case .checked:
            if node.interactionStates.contains(.checked) { return true }
            if case .checked(true) = node.controlState { return true }
            if boolAttr(node.attributes["isOn"]) || boolAttr(node.attributes["checked"]) {
                return true
            }
            return false

        case .invalid:
            if boolAttr(node.attributes["invalid"]) { return true }
            if node.attributes["aria-invalid"]?.lowercased() == "true" { return true }
            if boolAttr(node.attributes["required"]) {
                switch node.controlState {
                case let .text(value, _, _):
                    if value.isEmpty { return true }
                case let .selection(values):
                    if values.isEmpty { return true }
                case .checked(false):
                    return true
                default:
                    break
                }
            }
            if case let .numeric(val, minV, maxV, _) = node.controlState {
                if let minV, val < minV { return true }
                if let maxV, val > maxV { return true }
            }
            return false

        case .placeholderShown:
            guard let placeholder = node.attributes["placeholder"] ?? node.attributes["prompt"],
                  !placeholder.isEmpty
            else {
                return false
            }
            if case let .text(value, _, _) = node.controlState {
                return value.isEmpty
            }
            let currentText = node.attributes["value"] ?? node.attributes["text"] ?? ""
            return currentText.isEmpty

        case let .isSelectors(list), let .whereSelectors(list):
            for sel in list {
                if matchesComplexSelector(sel, at: idx, in: flat) {
                    return true
                }
            }
            return false

        case let .notSelectors(list):
            for sel in list {
                if matchesComplexSelector(sel, at: idx, in: flat) {
                    return false
                }
            }
            return true

        case let .hasSelectors(relativeList):
            for rel in relativeList {
                if matchesHasRelativeSelector(rel, anchorIdx: idx, in: flat) {
                    return true
                }
            }
            return false
        }
    }

    /// Evaluates `:has(<relative-selector>)` iteratively left-to-right from `anchorIdx` (zero recursion).
    private static func matchesHasRelativeSelector(
        _ relative: VSSRelativeSelector,
        anchorIdx: Int,
        in flat: [FlatNode]
    ) -> Bool {
        var steps: [(combinator: VSSCombinator, compound: VSSCompoundSelector)] = [
            (relative.leadingCombinator, relative.selector.head),
        ]
        for seg in relative.selector.tail {
            steps.append((seg.combinator, seg.compound))
        }

        // Worklist of `(currentNodeIdx, nextStepIdx)` states.
        var worklist: [(nodeIdx: Int, stepIdx: Int)] = [(anchorIdx, 0)]
        var visited: Set<UInt64> = []

        while let (curIdx, stepIdx) = worklist.popLast() {
            let (combinator, compound) = steps[stepIdx]
            let isLastStep = (stepIdx == steps.count - 1)

            func handleCandidate(_ candidateIdx: Int) -> Bool {
                guard flat[candidateIdx].kind == .element, !flat[candidateIdx].inInertSubtree else {
                    return false
                }
                if case let .slot(slotName) = compound.pseudoElement {
                    // For `:has(Section::slot(header))`: candidate is host; check if any direct child has slotName.
                    guard matchesCompoundSimples(compound.simples, at: candidateIdx, in: flat) else {
                        return false
                    }
                    let hasSlotChild = flat[candidateIdx].elementChildIndices.contains {
                        flat[$0].slotAttr == slotName
                    }
                    guard hasSlotChild else { return false }
                } else {
                    guard matchesCompoundSimples(compound.simples, at: candidateIdx, in: flat) else {
                        return false
                    }
                }
                if isLastStep {
                    return true
                }
                let nextStep = stepIdx + 1
                let key = (UInt64(candidateIdx) << 16) | UInt64(nextStep & 0xFFFF)
                if visited.insert(key).inserted {
                    worklist.append((candidateIdx, nextStep))
                }
                return false
            }

            switch combinator {
            case .child:
                for childIdx in flat[curIdx].elementChildIndices {
                    if handleCandidate(childIdx) { return true }
                }

            case .descendant:
                // Iterative DFS over descendants of `curIdx`.
                var descStack: [Int] = flat[curIdx].elementChildIndices
                while let descIdx = descStack.popLast() {
                    if handleCandidate(descIdx) { return true }
                    for childIdx in flat[descIdx].elementChildIndices {
                        descStack.append(childIdx)
                    }
                }

            case .nextSibling:
                if let nextSib = flat[curIdx].nextElementSibling {
                    if handleCandidate(nextSib) { return true }
                }

            case .subsequentSibling:
                var sib = flat[curIdx].nextElementSibling
                while let sibIdx = sib {
                    if handleCandidate(sibIdx) { return true }
                    sib = flat[sibIdx].nextElementSibling
                }
            }
        }

        return false
    }

    private static func isNodeDisabled(_ node: FlatNode) -> Bool {
        node.interactionStates.contains(.disabled) || boolAttr(node.attributes["disabled"])
    }

    private static func boolAttr(_ raw: String?) -> Bool {
        raw.map { $0 != "false" } ?? false
    }

    private static func asciiLowercased(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            if scalar.value >= 0x41 && scalar.value <= 0x5A,
               let lowered = UnicodeScalar(scalar.value + 0x20)
            {
                out.unicodeScalars.append(lowered)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    // MARK: - Phase 2 var() and attr() Substitution (§8)

    private enum ExpansionOutcome {
        case success(String)
        case invalid(String)
        case budgetExceeded(String)
    }

    private static func expandStatement(
        _ rawStatement: String,
        customProperties: [String: String],
        node: FlatNode,
        diagnostics: inout [VSSDiagnostic]
    ) -> String? {
        // Fast path: if statement contains neither `var(` nor `attr(` (case-insensitive), return as-is.
        if !mightContainSubstitutionFunction(rawStatement) {
            if rawStatement.utf8.count > LocalVSSLimits.maxVarExpandedBytes {
                diagnostics.append(
                    VSSDiagnostic(
                        message: "VSS modifier statement exceeded maximum length (\(LocalVSSLimits.maxVarExpandedBytes) bytes); skipping."
                    )
                )
                return nil
            }
            return rawStatement
        }

        var totalBytes = 0
        var activeVars: Set<String> = []
        switch expandText(
            rawStatement,
            customProperties: customProperties,
            node: node,
            activeVars: &activeVars,
            depth: 0,
            totalBytes: &totalBytes
        ) {
        case let .success(expanded):
            let trimmed = expanded.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case let .invalid(reason), let .budgetExceeded(reason):
            diagnostics.append(VSSDiagnostic(message: reason))
            return nil
        }
    }

    private static func mightContainSubstitutionFunction(_ s: String) -> Bool {
        let lower = asciiLowercased(s)
        return lower.contains("var(") || lower.contains("attr(")
    }

    private static func expandText(
        _ input: String,
        customProperties: [String: String],
        node: FlatNode,
        activeVars: inout Set<String>,
        depth: Int,
        totalBytes: inout Int
    ) -> ExpansionOutcome {
        guard depth <= LocalVSSLimits.maxVarExpansionDepth else {
            return .budgetExceeded(
                "Exceeded maximum var()/attr() substitution depth (\(LocalVSSLimits.maxVarExpansionDepth)); skipping statement."
            )
        }

        let chars = Array(input)
        let count = chars.count
        var output = ""
        output.reserveCapacity(min(count, 256))
        var i = 0
        var activeQuote: Character?

        func appendChar(_ c: Character) -> Bool {
            let b = c.utf8.count
            totalBytes += b
            if totalBytes > LocalVSSLimits.maxVarExpandedBytes {
                return false
            }
            output.append(c)
            return true
        }

        while i < count {
            let ch = chars[i]

            if let quote = activeQuote {
                guard appendChar(ch) else {
                    return .budgetExceeded("Exceeded maximum expanded modifier length (\(LocalVSSLimits.maxVarExpandedBytes) bytes); skipping statement.")
                }
                if ch == "\\" && i + 1 < count {
                    i += 1
                    guard appendChar(chars[i]) else {
                        return .budgetExceeded("Exceeded maximum expanded modifier length (\(LocalVSSLimits.maxVarExpandedBytes) bytes); skipping statement.")
                    }
                } else if ch == quote {
                    activeQuote = nil
                }
                i += 1
                continue
            }

            if ch == "\"" || ch == "'" {
                activeQuote = ch
                guard appendChar(ch) else {
                    return .budgetExceeded("Exceeded maximum expanded modifier length (\(LocalVSSLimits.maxVarExpandedBytes) bytes); skipping statement.")
                }
                i += 1
                continue
            }

            let prevIsIdent = (i > 0) && isIdentLikeChar(chars[i - 1])
            if !prevIsIdent {
                if matchFunctionPrefix("var(", in: chars, at: i) {
                    guard let (inner, nextIndex) = extractBalancedParenSpan(in: chars, openParenIndex: i + 3) else {
                        return .invalid("Unclosed var(...) call in VSS modifier statement; skipping.")
                    }
                    switch resolveVarCall(
                        inner: inner,
                        customProperties: customProperties,
                        node: node,
                        activeVars: &activeVars,
                        depth: depth + 1,
                        totalBytes: &totalBytes
                    ) {
                    case let .success(sub):
                        output.append(sub)
                        i = nextIndex
                        continue
                    case let .invalid(reason):
                        return .invalid(reason)
                    case let .budgetExceeded(reason):
                        return .budgetExceeded(reason)
                    }
                }

                if matchFunctionPrefix("attr(", in: chars, at: i) {
                    guard let (inner, nextIndex) = extractBalancedParenSpan(in: chars, openParenIndex: i + 4) else {
                        return .invalid("Unclosed attr(...) call in VSS modifier statement; skipping.")
                    }
                    switch resolveAttrCall(
                        inner: inner,
                        customProperties: customProperties,
                        node: node,
                        activeVars: &activeVars,
                        depth: depth + 1,
                        totalBytes: &totalBytes
                    ) {
                    case let .success(sub):
                        output.append(sub)
                        i = nextIndex
                        continue
                    case let .invalid(reason):
                        return .invalid(reason)
                    case let .budgetExceeded(reason):
                        return .budgetExceeded(reason)
                    }
                }
            }

            guard appendChar(ch) else {
                return .budgetExceeded("Exceeded maximum expanded modifier length (\(LocalVSSLimits.maxVarExpandedBytes) bytes); skipping statement.")
            }
            i += 1
        }

        return .success(output)
    }

    private static func resolveVarCall(
        inner: String,
        customProperties: [String: String],
        node: FlatNode,
        activeVars: inout Set<String>,
        depth: Int,
        totalBytes: inout Int
    ) -> ExpansionOutcome {
        guard depth <= LocalVSSLimits.maxVarExpansionDepth else {
            return .budgetExceeded(
                "Exceeded maximum var() substitution depth (\(LocalVSSLimits.maxVarExpansionDepth)); skipping statement."
            )
        }

        let (rawName, fallback) = splitFirstTopLevelComma(inner)
        let propName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidCustomPropertyName(propName) else {
            return .invalid("Invalid custom property name '\(propName)' in var(); skipping statement.")
        }

        if let rawValue = customProperties[propName], !activeVars.contains(propName) {
            activeVars.insert(propName)
            let savedBytes = totalBytes
            let subResult = expandText(
                rawValue,
                customProperties: customProperties,
                node: node,
                activeVars: &activeVars,
                depth: depth,
                totalBytes: &totalBytes
            )
            activeVars.remove(propName)

            switch subResult {
            case .success:
                return subResult
            case .budgetExceeded:
                return subResult
            case let .invalid(reason):
                if let fallback {
                    totalBytes = savedBytes
                    return expandText(
                        fallback.trimmingCharacters(in: .whitespacesAndNewlines),
                        customProperties: customProperties,
                        node: node,
                        activeVars: &activeVars,
                        depth: depth,
                        totalBytes: &totalBytes
                    )
                }
                return .invalid(reason)
            }
        }

        // Undefined or cyclic custom property.
        if let fallback {
            return expandText(
                fallback.trimmingCharacters(in: .whitespacesAndNewlines),
                customProperties: customProperties,
                node: node,
                activeVars: &activeVars,
                depth: depth,
                totalBytes: &totalBytes
            )
        }

        if activeVars.contains(propName) {
            return .invalid("Detected cyclic custom property reference 'var(\(propName))' without fallback; skipping statement.")
        }
        return .invalid("Unresolved custom property 'var(\(propName))' without fallback; skipping statement.")
    }

    private static func resolveAttrCall(
        inner: String,
        customProperties: [String: String],
        node: FlatNode,
        activeVars: inout Set<String>,
        depth: Int,
        totalBytes: inout Int
    ) -> ExpansionOutcome {
        guard depth <= LocalVSSLimits.maxVarExpansionDepth else {
            return .budgetExceeded(
                "Exceeded maximum attr() substitution depth (\(LocalVSSLimits.maxVarExpansionDepth)); skipping statement."
            )
        }

        let (headPart, fallback) = splitFirstTopLevelComma(inner)
        let trimmedHead = headPart.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let (attrName, attrType) = parseAttrHeader(trimmedHead) else {
            return .invalid("Invalid attr(\(trimmedHead)) syntax; skipping statement.")
        }

        // Exact case-sensitive DOM attribute lookup (§8.3).
        if let rawAttrValue = node.attributes[attrName],
           let serialized = validateAndSerializeAttrValue(rawAttrValue, as: attrType)
        {
            totalBytes += serialized.utf8.count
            if totalBytes > LocalVSSLimits.maxVarExpandedBytes {
                return .budgetExceeded("Exceeded maximum expanded modifier length (\(LocalVSSLimits.maxVarExpandedBytes) bytes); skipping statement.")
            }
            return .success(serialized)
        }

        // Missing or type-invalid attribute: evaluate fallback recursively if present.
        if let fallback {
            return expandText(
                fallback.trimmingCharacters(in: .whitespacesAndNewlines),
                customProperties: customProperties,
                node: node,
                activeVars: &activeVars,
                depth: depth,
                totalBytes: &totalBytes
            )
        }

        return .invalid("Missing or invalid DOM attribute '\(attrName)' for attr() without fallback; skipping statement.")
    }

    private enum VSSAttrType: String {
        case string = "<string>"
        case number = "<number>"
        case integer = "<integer>"
        case length = "<length>"
        case color = "<color>"
        case angle = "<angle>"
        case url = "<url>"
        case boolean = "<boolean>"
        case ident = "<ident>"
        case anyToken = "*"
    }

    private static func parseAttrHeader(_ head: String) -> (name: String, type: VSSAttrType)? {
        guard !head.isEmpty else { return nil }
        let chars = Array(head)
        let count = chars.count
        var i = 0

        // Read attribute name (case-sensitive).
        while i < count && !chars[i].isWhitespace && chars[i] != "(" && chars[i] != ")" {
            i += 1
        }
        guard i > 0 else { return nil }
        let attrName = String(chars[0..<i])
        // Validate attribute name contains only legal identifier characters.
        guard attrName.allSatisfy({ isAttrNameChar($0) }) else { return nil }

        while i < count && chars[i].isWhitespace {
            i += 1
        }
        if i == count {
            return (attrName, .string)
        }

        // Optional `type(<type-token>)`
        let remaining = String(chars[i..<count])
        let lowerRem = asciiLowercased(remaining)
        guard lowerRem.hasPrefix("type("), remaining.hasSuffix(")") else {
            return nil
        }
        let typeInner = String(remaining.dropFirst(5).dropLast())
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let attrType = VSSAttrType(rawValue: typeInner) else {
            return nil
        }
        return (attrName, attrType)
    }

    private static func validateAndSerializeAttrValue(_ raw: String, as type: VSSAttrType) -> String? {
        switch type {
        case .string:
            return quoteEscapedStringLiteral(raw)

        case .number:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard VSSMediaEvaluator.parseFiniteDecimal(trimmed) != nil else { return nil }
            return trimmed

        case .integer:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let digits = (trimmed.first == "+" || trimmed.first == "-") ? trimmed.dropFirst() : trimmed[...]
            guard !digits.isEmpty, digits.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                  Int64(trimmed) != nil
            else {
                return nil
            }
            return trimmed

        case .length:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed == "0" || trimmed == "+0" || trimmed == "-0" {
                return trimmed
            }
            let lower = asciiLowercased(trimmed)
            let lengthUnits = [
                "vmin", "vmax", "rem", "px", "pt", "dp", "sp", "em", "vw", "vh",
                "cm", "mm", "in", "pc", "ch", "ex", "q",
            ]
            for unit in lengthUnits {
                if lower.hasSuffix(unit) {
                    let numPart = String(trimmed.dropLast(unit.count))
                    guard VSSMediaEvaluator.parseFiniteDecimal(numPart) != nil else { return nil }
                    return trimmed
                }
            }
            return nil

        case .angle:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed == "0" || trimmed == "+0" || trimmed == "-0" {
                return trimmed
            }
            let lower = asciiLowercased(trimmed)
            for unit in ["grad", "turn", "deg", "rad"] {
                if lower.hasSuffix(unit) {
                    let numPart = String(trimmed.dropLast(unit.count))
                    guard VSSMediaEvaluator.parseFiniteDecimal(numPart) != nil else { return nil }
                    return trimmed
                }
            }
            return nil

        case .color:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidColorToken(trimmed) else { return nil }
            return trimmed

        case .url:
            var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty else { return nil }
            let lower = asciiLowercased(candidate)
            if lower.hasPrefix("url(") && candidate.hasSuffix(")") {
                candidate = String(candidate.dropFirst(4).dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count >= 2,
                   let first = candidate.first,
                   let last = candidate.last,
                   (first == "\"" || first == "'"),
                   first == last
                {
                    candidate = String(candidate.dropFirst().dropLast())
                }
            }
            guard !candidate.isEmpty,
                  !candidate.contains(where: { $0.isWhitespace }),
                  LocalVSSParser.resolveAndSanitizeURL(candidate, baseURL: nil, allowDataScheme: true) != nil
            else {
                return nil
            }
            return "url(\(quoteEscapedStringLiteral(candidate)))"

        case .boolean:
            let lower = asciiLowercased(raw.trimmingCharacters(in: .whitespacesAndNewlines))
            if lower == "true" { return "true" }
            if lower == "false" { return "false" }
            return nil

        case .ident:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidSingleIdent(trimmed) else { return nil }
            return trimmed

        case .anyToken:
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, isBalancedInjectionSafeTokenSequence(trimmed) else {
                return nil
            }
            return trimmed
        }
    }

    private static func quoteEscapedStringLiteral(_ value: String) -> String {
        var out = "\""
        out.reserveCapacity(value.count + 2)
        for ch in value {
            switch ch {
            case "\\": out.append("\\\\")
            case "\"": out.append("\\\"")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            default: out.append(ch)
            }
        }
        out.append("\"")
        return out
    }

    private static func isValidColorToken(_ s: String) -> Bool {
        guard !s.isEmpty, isBalancedInjectionSafeTokenSequence(s) else { return false }

        // 1. Hex color: #RGB, #RGBA, #RRGGBB, #RRGGBBAA
        if s.hasPrefix("#") {
            let hex = s.dropFirst()
            guard hex.count == 3 || hex.count == 4 || hex.count == 6 || hex.count == 8 else {
                return false
            }
            return hex.allSatisfy { ch in
                guard let a = ch.asciiValue else { return false }
                return (a >= 0x30 && a <= 0x39)
                    || (a >= 0x41 && a <= 0x46)
                    || (a >= 0x61 && a <= 0x66)
            }
        }

        // 2. Dialect dot-enum token (e.g., `.blue`, `.primary`, `.blue.opacity(0.5)`).
        if s.hasPrefix(".") {
            let rest = s.dropFirst()
            guard let first = rest.first,
                  (first >= "a" && first <= "z") || (first >= "A" && first <= "Z") || first == "_"
            else {
                return false
            }
            var parenDepth = 0
            for ch in rest {
                if ch == "(" { parenDepth += 1 }
                else if ch == ")" && parenDepth > 0 { parenDepth -= 1 }
                else if parenDepth == 0 && ch.isWhitespace {
                    return false
                }
            }
            return true
        }

        let lower = asciiLowercased(s)

        // 3. CSS color function: rgb(...), rgba(...), hsl(...), hsla(...), hwb(...), oklch(...), etc.
        let colorFunctions = [
            "rgb(", "rgba(", "hsl(", "hsla(", "hwb(",
            "lab(", "lch(", "oklab(", "oklch(", "color(", "color-mix(", "light-dark(",
        ]
        for fn in colorFunctions {
            if lower.hasPrefix(fn) && lower.hasSuffix(")") && s.count > fn.count + 1 {
                return true
            }
        }

        // 4. CSS Color 4 named colors + semantic keywords.
        return cssNamedColors.contains(lower)
    }

    private static let cssNamedColors: Set<String> = [
        "aliceblue", "antiquewhite", "aqua", "aquamarine", "azure", "beige", "bisque", "black",
        "blanchedalmond", "blue", "blueviolet", "brown", "burlywood", "cadetblue", "chartreuse",
        "chocolate", "coral", "cornflowerblue", "cornsilk", "crimson", "cyan", "darkblue",
        "darkcyan", "darkgoldenrod", "darkgray", "darkgreen", "darkgrey", "darkkhaki",
        "darkmagenta", "darkolivegreen", "darkorange", "darkorchid", "darkred", "darksalmon",
        "darkseagreen", "darkslateblue", "darkslategray", "darkslategrey", "darkturquoise",
        "darkviolet", "deeppink", "deepskyblue", "dimgray", "dimgrey", "dodgerblue", "firebrick",
        "floralwhite", "forestgreen", "fuchsia", "gainsboro", "ghostwhite", "gold", "goldenrod",
        "gray", "green", "greenyellow", "grey", "honeydew", "hotpink", "indianred", "indigo",
        "ivory", "khaki", "lavender", "lavenderblush", "lawngreen", "lemonchiffon", "lightblue",
        "lightcoral", "lightcyan", "lightgoldenrodyellow", "lightgray", "lightgreen", "lightgrey",
        "lightpink", "lightsalmon", "lightseagreen", "lightskyblue", "lightslategray",
        "lightslategrey", "lightsteelblue", "lightyellow", "lime", "limegreen", "linen", "magenta",
        "maroon", "mediumaquamarine", "mediumblue", "mediumorchid", "mediumpurple",
        "mediumseagreen", "mediumslateblue", "mediumspringgreen", "mediumturquoise",
        "mediumvioletred", "midnightblue", "mintcream", "mistyrose", "moccasin", "navajowhite",
        "navy", "oldlace", "olive", "olivedrab", "orange", "orangered", "orchid", "palegoldenrod",
        "palegreen", "paleturquoise", "palevioletred", "papayawhip", "peachpuff", "peru", "pink",
        "plum", "powderblue", "purple", "rebeccapurple", "red", "rosybrown", "royalblue",
        "saddlebrown", "salmon", "sandybrown", "seagreen", "seashell", "sienna", "silver",
        "skyblue", "slateblue", "slategray", "slategrey", "snow", "springgreen", "steelblue",
        "tan", "teal", "thistle", "tomato", "turquoise", "violet", "wheat", "white", "whitesmoke",
        "yellow", "yellowgreen",
        // CSS & platform semantic keywords
        "transparent", "currentcolor", "clear", "mint", "primary", "secondary", "accentcolor",
    ]

    private static func isValidSingleIdent(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        let chars = Array(s)
        var i = 0
        if chars[0] == "-" {
            guard chars.count >= 2 else { return false }
            i = 1
        }
        guard isIdentStartChar(chars[i]) else { return false }
        i += 1
        while i < chars.count {
            guard isIdentLikeChar(chars[i]) else { return false }
            i += 1
        }
        return true
    }

    private static func isBalancedInjectionSafeTokenSequence(_ s: String) -> Bool {
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0
        var activeQuote: Character?
        let chars = Array(s)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if let quote = activeQuote {
                if c == "\\" && i + 1 < chars.count {
                    i += 2
                    continue
                }
                if c == quote { activeQuote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" { activeQuote = c; i += 1; continue }
            if c == "(" { parenDepth += 1 }
            else if c == ")" {
                if parenDepth == 0 { return false }
                parenDepth -= 1
            } else if c == "[" { bracketDepth += 1 }
            else if c == "]" {
                if bracketDepth == 0 { return false }
                bracketDepth -= 1
            } else if c == "{" { braceDepth += 1 }
            else if c == "}" {
                if braceDepth == 0 { return false }
                braceDepth -= 1
            } else if c == ";" && parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 {
                return false
            }
            i += 1
        }

        return parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 && activeQuote == nil
    }

    private static func isIdentStartChar(_ ch: Character) -> Bool {
        if ch == "_" { return true }
        if let ascii = ch.asciiValue {
            return (ascii >= 0x41 && ascii <= 0x5A) || (ascii >= 0x61 && ascii <= 0x7A)
        }
        return true
    }

    private static func isIdentLikeChar(_ ch: Character) -> Bool {
        if ch == "_" || ch == "-" { return true }
        if let ascii = ch.asciiValue {
            return (ascii >= 0x41 && ascii <= 0x5A)
                || (ascii >= 0x61 && ascii <= 0x7A)
                || (ascii >= 0x30 && ascii <= 0x39)
        }
        return true
    }

    private static func isAttrNameChar(_ ch: Character) -> Bool {
        isIdentLikeChar(ch) || ch == ":"
    }

    private static func isValidCustomPropertyName(_ name: String) -> Bool {
        guard name.hasPrefix("--"), name.count >= 3 else { return false }
        return name.dropFirst(2).allSatisfy { isIdentLikeChar($0) }
    }

    private static func matchFunctionPrefix(_ prefix: String, in chars: [Character], at index: Int) -> Bool {
        let pChars = Array(prefix)
        guard index + pChars.count <= chars.count else { return false }
        for k in 0..<pChars.count {
            let c = chars[index + k]
            let lowerChar: Character
            if let ascii = c.asciiValue, ascii >= 0x41 && ascii <= 0x5A {
                lowerChar = Character(UnicodeScalar(ascii + 0x20))
            } else {
                lowerChar = c
            }
            if lowerChar != pChars[k] {
                return false
            }
        }
        return true
    }

    private static func extractBalancedParenSpan(
        in chars: [Character],
        openParenIndex: Int
    ) -> (inner: String, nextIndex: Int)? {
        guard openParenIndex < chars.count, chars[openParenIndex] == "(" else { return nil }
        var i = openParenIndex + 1
        let start = i
        var depth = 1
        var activeQuote: Character?

        while i < chars.count && depth > 0 {
            let c = chars[i]
            if let quote = activeQuote {
                if c == "\\" && i + 1 < chars.count {
                    i += 2
                    continue
                }
                if c == quote { activeQuote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" {
                activeQuote = c
                i += 1
                continue
            }
            if c == "(" { depth += 1 }
            else if c == ")" {
                depth -= 1
                if depth == 0 {
                    return (String(chars[start..<i]), i + 1)
                }
            }
            i += 1
        }
        return nil
    }

    private static func splitFirstTopLevelComma(_ input: String) -> (String, String?) {
        let chars = Array(input)
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0
        var activeQuote: Character?
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if let quote = activeQuote {
                if c == "\\" && i + 1 < chars.count {
                    i += 2
                    continue
                }
                if c == quote { activeQuote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" { activeQuote = c; i += 1; continue }
            if c == "(" { parenDepth += 1 }
            else if c == ")" && parenDepth > 0 { parenDepth -= 1 }
            else if c == "[" { bracketDepth += 1 }
            else if c == "]" && bracketDepth > 0 { bracketDepth -= 1 }
            else if c == "{" { braceDepth += 1 }
            else if c == "}" && braceDepth > 0 { braceDepth -= 1 }
            else if c == "," && parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 {
                return (String(chars[0..<i]), String(chars[(i + 1)...]))
            }
            i += 1
        }
        return (input, nil)
    }
}
