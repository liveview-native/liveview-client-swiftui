import Foundation
import FyreBridge

/// Strict case-sensitive VML fixtures and DOM mutation helpers for the Fyre SwiftUI Showcase.
///
/// Every fixture uses PascalCase SwiftUI VML tags and canonical `style="..."` modifier chains.
/// On watchOS and tvOS, `active*` properties serve purpose-built Apple Watch OLED and
/// Apple TV 10-foot widescreen VML layouts while sharing the exact same interactive IDs.
public enum ShowcaseFixtures {
    public static let benchmarkRowCount = 100
    public static let benchmarkOpsPerBurst = benchmarkRowCount * 2

    public static let detail1Path = "/detail/1"
    public static let detail2Path = "/detail/2"
    public static let navigationSheetPath = "/navigation/sheet"
    public static let missingRoutePath = "/missing-404"
    public static let lifecycleCachedPath = "/lifecycle/cached"
    public static let lifecycleUncachedPath = "/lifecycle/uncached"
    public static let lifecycleError503Path = "/lifecycle/error-503"

    public static var detail1URL: URL { previewURL(path: detail1Path) }
    public static var detail2URL: URL { previewURL(path: detail2Path) }
    public static var navigationSheetURL: URL { previewURL(path: navigationSheetPath) }
    public static var missingRouteURL: URL { previewURL(path: missingRoutePath) }
    public static var lifecycleCachedURL: URL { previewURL(path: lifecycleCachedPath) }
    public static var lifecycleUncachedURL: URL { previewURL(path: lifecycleUncachedPath) }
    public static var lifecycleError503URL: URL { previewURL(path: lifecycleError503Path) }

    public static func previewURL(path: String) -> URL {
        var components = URLComponents()
        components.scheme = "fyre"
        components.host = "showcase"
        components.path = path.hasPrefix("/") ? path : "/\(path)"
        return components.url ?? URL(fileURLWithPath: path)
    }

    // MARK: - Platform-Selected Active VML

    public static var activeCounterVML: String {
        #if os(watchOS)
        return watchCounterVML
        #elseif os(tvOS)
        return tvCounterVML
        #else
        return counterVML
        #endif
    }

    public static var activeTypographyVML: String {
        #if os(watchOS)
        return watchTypographyVML
        #elseif os(tvOS)
        return tvTypographyVML
        #else
        return typographyVML
        #endif
    }

    public static var activeVSSStylesheetsVML: String {
        #if os(watchOS)
        return watchVSSStylesheetsVML
        #elseif os(tvOS)
        return tvVSSStylesheetsVML
        #else
        return vssStylesheetsVML
        #endif
    }

    public static var activeButtonsAndMenusVML: String {
        #if os(watchOS)
        return watchButtonsAndMenusVML
        #elseif os(tvOS)
        return tvButtonsAndMenusVML
        #else
        return buttonsAndMenusVML
        #endif
    }

    public static var activeFormsVML: String {
        #if os(watchOS)
        return watchFormsVML
        #elseif os(tvOS)
        return tvFormsVML
        #else
        return formsVML
        #endif
    }

    public static var activeIndicatorsVML: String {
        #if os(watchOS)
        return watchIndicatorsVML
        #elseif os(tvOS)
        return tvIndicatorsVML
        #else
        return indicatorsVML
        #endif
    }

    public static var activeLayoutAndGridsVML: String {
        #if os(watchOS)
        return watchLayoutAndGridsVML
        #elseif os(tvOS)
        return tvLayoutAndGridsVML
        #else
        return layoutAndGridsVML
        #endif
    }

    public static var activeCollectionsVML: String {
        activeCollectionsVML(filter: "all", selectedRow: nil)
    }

    public static func activeCollectionsVML(filter: String, selectedRow: String?) -> String {
        #if os(watchOS)
        return watchCollectionsVML(filter: filter, selectedRow: selectedRow)
        #elseif os(tvOS)
        return tvCollectionsVML(filter: filter, selectedRow: selectedRow)
        #else
        return collectionsVML(filter: filter, selectedRow: selectedRow)
        #endif
    }

    public static var activeGraphicsAndEffectsVML: String {
        #if os(watchOS)
        return watchGraphicsAndEffectsVML
        #elseif os(tvOS)
        return tvGraphicsAndEffectsVML
        #else
        return graphicsAndEffectsVML
        #endif
    }

    public static var activeAnimationsVML: String {
        #if os(watchOS)
        return watchAnimationsVML
        #elseif os(tvOS)
        return tvAnimationsVML
        #else
        return animationsVML
        #endif
    }

    public static var activeImagesAndSymbolsVML: String {
        #if os(watchOS)
        return watchImagesAndSymbolsVML
        #elseif os(tvOS)
        return tvImagesAndSymbolsVML
        #else
        return imagesAndSymbolsVML
        #endif
    }

    public static var activeNavigationRootVML: String {
        #if os(watchOS)
        return watchNavigationRootVML
        #elseif os(tvOS)
        return tvNavigationRootVML
        #else
        return navigationRootVML
        #endif
    }

    public static var activeDetail1VML: String {
        #if os(watchOS)
        return watchDetail1VML
        #elseif os(tvOS)
        return tvDetail1VML
        #else
        return detail1VML
        #endif
    }

    public static var activeDetail2VML: String {
        #if os(watchOS)
        return watchDetail2VML
        #elseif os(tvOS)
        return tvDetail2VML
        #else
        return detail2VML
        #endif
    }

    public static var activeNavigationSheetVML: String {
        #if os(watchOS)
        return watchNavigationSheetVML
        #elseif os(tvOS)
        return tvNavigationSheetVML
        #else
        return navigationSheetVML
        #endif
    }

    public static var activeLifecycleAndPWAVML: String {
        #if os(watchOS)
        return watchLifecycleAndPWAVML
        #elseif os(tvOS)
        return tvLifecycleAndPWAVML
        #else
        return lifecycleAndPWAVML
        #endif
    }

    public static var activeLifecycleCachedVML: String {
        #if os(watchOS)
        return watchLifecycleCachedVML
        #elseif os(tvOS)
        return tvLifecycleCachedVML
        #else
        return lifecycleCachedVML
        #endif
    }

    public static var activeLifecycleUncachedVML: String {
        #if os(watchOS)
        return watchLifecycleUncachedVML
        #elseif os(tvOS)
        return tvLifecycleUncachedVML
        #else
        return lifecycleUncachedVML
        #endif
    }

    public static var activeResiliencyLabCleanVML: String {
        activeResiliencyLabVML(scenario: "clean")
    }

    public static func activeResiliencyLabVML(scenario: String) -> String {
        #if os(watchOS)
        return watchResiliencyLabVML(scenario: scenario)
        #elseif os(tvOS)
        return tvResiliencyLabVML(scenario: scenario)
        #else
        return resiliencyLabVML(scenario: scenario)
        #endif
    }

    public static var activeBenchmarkVML: String {
        #if os(watchOS)
        return watchBenchmarkVML
        #elseif os(tvOS)
        return tvBenchmarkVML
        #else
        return benchmarkVML
        #endif
    }

    /// Registers all showcase routes (including the RFC 9110 `Accept`-negotiated
    /// `/device-native` dynamic route and sub-routes) on a shared `LocalVMLMockHost`.
    public static func registerAllRoutes(on host: LocalVMLMockHost) {
        host.registerStylesheet(
            vssTokensStylesheetPath,
            vss: vssTokensStylesheet,
            contentType: "text/vss"
        )
        host.registerOfflineCachedStylesheet(
            vssTokensStylesheetPath,
            vss: vssTokensStylesheet,
            contentType: "text/vss"
        )
        host.registerStylesheet(
            vssShowcaseStylesheetPath,
            vss: vssShowcaseStylesheet,
            contentType: "text/swiftui+vss"
        )
        host.registerOfflineCachedStylesheet(
            vssShowcaseStylesheetPath,
            vss: vssShowcaseStylesheet,
            contentType: "text/swiftui+vss"
        )

        host.registerRoute(ShowcaseRoute.counter.rawValue, vml: activeCounterVML)
        host.registerDynamicRoute(ShowcaseRoute.deviceNative.rawValue) { _, acceptHeader, parsed in
            deviceNativeVML(acceptHeader: acceptHeader, parsed: parsed)
        }
        host.registerRoute(ShowcaseRoute.typography.rawValue, vml: activeTypographyVML)
        host.registerRoute(ShowcaseRoute.vssStylesheets.rawValue, vml: activeVSSStylesheetsVML)
        host.registerRoute(ShowcaseRoute.buttonsAndMenus.rawValue, vml: activeButtonsAndMenusVML)
        host.registerRoute(ShowcaseRoute.forms.rawValue, vml: activeFormsVML)
        host.registerRoute(ShowcaseRoute.indicators.rawValue, vml: activeIndicatorsVML)
        host.registerRoute(ShowcaseRoute.layoutAndGrids.rawValue, vml: activeLayoutAndGridsVML)
        host.registerRoute(ShowcaseRoute.collections.rawValue, vml: activeCollectionsVML)
        host.registerRoute(ShowcaseRoute.graphicsAndEffects.rawValue, vml: activeGraphicsAndEffectsVML)
        host.registerRoute(ShowcaseRoute.animations.rawValue, vml: activeAnimationsVML)
        host.registerRoute(ShowcaseRoute.imagesAndSymbols.rawValue, vml: activeImagesAndSymbolsVML)
        host.registerRoute(ShowcaseRoute.navigation.rawValue, vml: activeNavigationRootVML)
        host.registerRoute(detail1Path, vml: activeDetail1VML)
        host.registerRoute(detail2Path, vml: activeDetail2VML)
        host.registerRoute(navigationSheetPath, vml: activeNavigationSheetVML)
        host.registerRoute(ShowcaseRoute.lifecycleAndPWA.rawValue, vml: activeLifecycleAndPWAVML)
        host.registerOfflineCachedRoute(lifecycleCachedPath, vml: activeLifecycleCachedVML)
        host.registerRoute(lifecycleUncachedPath, vml: activeLifecycleUncachedVML)
        host.registerFailingRoute(
            lifecycleError503Path,
            statusCode: 503,
            message: "Upstream database temporarily unavailable (simulated HTTP 503).",
            isOffline: false
        )
        host.registerRoute(ShowcaseRoute.resiliencyLab.rawValue, vml: activeResiliencyLabCleanVML)
        host.registerRoute(ShowcaseRoute.benchmark.rawValue, vml: activeBenchmarkVML)
    }

    /// Returns the raw VML source for a given preview URL or fallback route (for the VML inspector).
    public static func vmlSource(for url: URL?, fallback route: ShowcaseRoute) -> String {
        switch url?.path ?? route.rawValue {
        case ShowcaseRoute.counter.rawValue:
            return activeCounterVML
        case ShowcaseRoute.deviceNative.rawValue:
            let profile = FyreClientProfile.currentSystemDefault()
            let header = profile.acceptHeaderValue
            let parsed = FyreAcceptHeader.parse(header, fallbackProfile: profile)
                ?? FyreAcceptHeader(
                    rawHeader: header,
                    mediaType: FyreMediaType.swiftUIVML,
                    quality: 1.0,
                    parameters: Dictionary(uniqueKeysWithValues: profile.orderedParameters),
                    profile: profile
                )
            return deviceNativeVML(acceptHeader: header, parsed: parsed)
        case ShowcaseRoute.typography.rawValue:
            return activeTypographyVML
        case ShowcaseRoute.vssStylesheets.rawValue:
            return activeVSSStylesheetsVML
        case ShowcaseRoute.buttonsAndMenus.rawValue:
            return activeButtonsAndMenusVML
        case ShowcaseRoute.forms.rawValue:
            return activeFormsVML
        case ShowcaseRoute.indicators.rawValue:
            return activeIndicatorsVML
        case ShowcaseRoute.layoutAndGrids.rawValue:
            return activeLayoutAndGridsVML
        case ShowcaseRoute.collections.rawValue:
            return activeCollectionsVML
        case ShowcaseRoute.graphicsAndEffects.rawValue:
            return activeGraphicsAndEffectsVML
        case ShowcaseRoute.animations.rawValue:
            return activeAnimationsVML
        case ShowcaseRoute.imagesAndSymbols.rawValue:
            return activeImagesAndSymbolsVML
        case ShowcaseRoute.navigation.rawValue:
            return activeNavigationRootVML
        case detail1Path:
            return activeDetail1VML
        case detail2Path:
            return activeDetail2VML
        case navigationSheetPath:
            return activeNavigationSheetVML
        case ShowcaseRoute.lifecycleAndPWA.rawValue:
            return activeLifecycleAndPWAVML
        case lifecycleCachedPath:
            return activeLifecycleCachedVML
        case lifecycleUncachedPath:
            return activeLifecycleUncachedVML
        case ShowcaseRoute.resiliencyLab.rawValue:
            return activeResiliencyLabCleanVML
        case ShowcaseRoute.benchmark.rawValue:
            return activeBenchmarkVML
        default:
            return activeCounterVML
        }
    }

    /// All clean (non-adversarial) default iOS/macOS/visionOS VML documents registered in the showcase.
    public static var allCleanDocuments: [(name: String, vml: String)] {
        [
            ("counter", counterVML),
            ("typography", typographyVML),
            ("vssStylesheets", vssStylesheetsVML),
            ("buttonsAndMenus", buttonsAndMenusVML),
            ("forms", formsVML),
            ("indicators", indicatorsVML),
            ("layoutAndGrids", layoutAndGridsVML),
            ("collections", collectionsVML),
            ("graphicsAndEffects", graphicsAndEffectsVML),
            ("animations", animationsVML),
            ("imagesAndSymbols", imagesAndSymbolsVML),
            ("navigationRoot", navigationRootVML),
            ("detail1", detail1VML),
            ("detail2", detail2VML),
            ("navigationSheet", navigationSheetVML),
            ("resiliencyLabClean", resiliencyLabCleanVML),
            ("benchmark", benchmarkVML),
            ("lifecycleAndPWA", lifecycleAndPWAVML),
            ("lifecycleCached", lifecycleCachedVML),
            ("lifecycleUncached", lifecycleUncachedVML),
        ]
    }

    // MARK: - Subtree Lookup & Mutation Builders

    /// Finds a node in `root` by its engine-assigned `FyreNodeID` iteratively.
    public static func findNode(withID targetID: FyreNodeID, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
        var stack: [FyreSubtreeNode] = [root]
        while let current = stack.popLast() {
            if current.id == targetID {
                return current
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    /// Finds an element node in `root` by its exact case-sensitive `id` attribute iteratively.
    public static func findElement(withElementID elementID: String, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
        var stack: [FyreSubtreeNode] = [root]
        while let current = stack.popLast() {
            if current.kind == .element && current.attributes["id"] == elementID {
                return current
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    /// Indexes all element nodes with an `id` attribute in a single iterative O(N) pass.
    public static func indexElementsByID(in root: FyreSubtreeNode) -> [String: FyreSubtreeNode] {
        var index: [String: FyreSubtreeNode] = [:]
        var stack: [FyreSubtreeNode] = [root]
        while let current = stack.popLast() {
            if current.kind == .element, let elementID = current.attributes["id"] {
                index[elementID] = current
            }
            for child in current.children.reversed() {
                stack.append(child)
            }
        }
        return index
    }

    /// Builds a `RenderOp` updating the textual display of the element identified by `elementID`.
    public static func textUpdateOp(
        elementID: String,
        text: String,
        in root: FyreSubtreeNode
    ) -> RenderOp? {
        guard let element = findElement(withElementID: elementID, in: root) else {
            return nil
        }
        return textUpdateOp(for: element, text: text)
    }

    public static func textUpdateOp(for element: FyreSubtreeNode, text: String) -> RenderOp {
        if let textChild = element.children.first(where: { $0.kind == .text }) {
            return .setText(nodeID: textChild.id, text: text)
        }
        return .setAttribute(nodeID: element.id, name: "content", value: text)
    }

    /// Builds a `RenderOp.setAttribute` targeting the element with `elementID`.
    public static func attributeUpdateOp(
        elementID: String,
        name: String,
        value: String,
        in root: FyreSubtreeNode
    ) -> RenderOp? {
        guard let element = findElement(withElementID: elementID, in: root) else {
            return nil
        }
        return .setAttribute(nodeID: element.id, name: name, value: value)
    }

    /// Builds an exact 200-op `RenderOp` burst mutating all 100 benchmark cells (`.setText` + `.setAttribute`).
    public static func buildBenchmarkBurstOps(
        burstIndex: Int,
        in root: FyreSubtreeNode
    ) -> [RenderOp] {
        let indexed = indexElementsByID(in: root)
        var ops: [RenderOp] = []
        ops.reserveCapacity(benchmarkOpsPerBurst)

        for row in 0..<benchmarkRowCount {
            guard let element = indexed["bench-cell-\(row)"] else {
                continue
            }
            let token = (burstIndex &* 31 &+ row) % 1000
            let formattedToken = String(format: "%03d", token)
            ops.append(textUpdateOp(for: element, text: "burst #\(burstIndex)   val \(formattedToken)"))
            ops.append(.setAttribute(nodeID: element.id, name: "data-burst", value: "\(burstIndex)"))
        }

        return ops
    }

    /// Computes nearest-rank percentile `p` in `[0, 1]` over latency samples.
    public static func percentile(_ p: Double, in samples: [Double]) -> Double? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let clamped = min(max(p, 0.0), 1.0)
        let rawIndex = Int(ceil(clamped * Double(sorted.count))) - 1
        let index = min(max(rawIndex, 0), sorted.count - 1)
        return sorted[index]
    }
}
