import Foundation
import FyreBridge

/// Strict case-sensitive VML fixtures and DOM mutation helpers for the Fyre SwiftUI Showcase.
///
/// Every fixture uses PascalCase SwiftUI VML tags and canonical `style="..."` modifier chains.
public enum ShowcaseFixtures {
    public static let benchmarkRowCount = 100
    public static let benchmarkOpsPerBurst = benchmarkRowCount * 2

    public static let detail1Path = "/detail/1"
    public static let detail2Path = "/detail/2"
    public static let navigationSheetPath = "/navigation/sheet"
    public static let missingRoutePath = "/missing-404"

    public static var detail1URL: URL { previewURL(path: detail1Path) }
    public static var detail2URL: URL { previewURL(path: detail2Path) }
    public static var navigationSheetURL: URL { previewURL(path: navigationSheetPath) }
    public static var missingRouteURL: URL { previewURL(path: missingRoutePath) }

    public static func previewURL(path: String) -> URL {
        var components = URLComponents()
        components.scheme = "fyre"
        components.host = "showcase"
        components.path = path.hasPrefix("/") ? path : "/\(path)"
        return components.url ?? URL(fileURLWithPath: path)
    }

    /// Registers all 12 static showcase routes (plus sub-routes) on a shared `LocalVMLMockHost`.
    public static func registerAllRoutes(on host: LocalVMLMockHost) {
        host.registerRoute(ShowcaseRoute.counter.rawValue, vml: counterVML)
        host.registerRoute(ShowcaseRoute.typography.rawValue, vml: typographyVML)
        host.registerRoute(ShowcaseRoute.buttonsAndMenus.rawValue, vml: buttonsAndMenusVML)
        host.registerRoute(ShowcaseRoute.forms.rawValue, vml: formsVML)
        host.registerRoute(ShowcaseRoute.indicators.rawValue, vml: indicatorsVML)
        host.registerRoute(ShowcaseRoute.layoutAndGrids.rawValue, vml: layoutAndGridsVML)
        host.registerRoute(ShowcaseRoute.collections.rawValue, vml: collectionsVML)
        host.registerRoute(ShowcaseRoute.graphicsAndEffects.rawValue, vml: graphicsAndEffectsVML)
        host.registerRoute(ShowcaseRoute.imagesAndSymbols.rawValue, vml: imagesAndSymbolsVML)
        host.registerRoute(ShowcaseRoute.navigation.rawValue, vml: navigationRootVML)
        host.registerRoute(detail1Path, vml: detail1VML)
        host.registerRoute(detail2Path, vml: detail2VML)
        host.registerRoute(navigationSheetPath, vml: navigationSheetVML)
        host.registerRoute(ShowcaseRoute.resiliencyLab.rawValue, vml: resiliencyLabCleanVML)
        host.registerRoute(ShowcaseRoute.benchmark.rawValue, vml: benchmarkVML)
    }

    /// Returns the raw VML source for a given preview URL or fallback route (for the VML inspector).
    public static func vmlSource(for url: URL?, fallback route: ShowcaseRoute) -> String {
        switch url?.path ?? route.rawValue {
        case ShowcaseRoute.counter.rawValue:
            return counterVML
        case ShowcaseRoute.typography.rawValue:
            return typographyVML
        case ShowcaseRoute.buttonsAndMenus.rawValue:
            return buttonsAndMenusVML
        case ShowcaseRoute.forms.rawValue:
            return formsVML
        case ShowcaseRoute.indicators.rawValue:
            return indicatorsVML
        case ShowcaseRoute.layoutAndGrids.rawValue:
            return layoutAndGridsVML
        case ShowcaseRoute.collections.rawValue:
            return collectionsVML
        case ShowcaseRoute.graphicsAndEffects.rawValue:
            return graphicsAndEffectsVML
        case ShowcaseRoute.imagesAndSymbols.rawValue:
            return imagesAndSymbolsVML
        case ShowcaseRoute.navigation.rawValue:
            return navigationRootVML
        case detail1Path:
            return detail1VML
        case detail2Path:
            return detail2VML
        case navigationSheetPath:
            return navigationSheetVML
        case ShowcaseRoute.resiliencyLab.rawValue:
            return resiliencyLabCleanVML
        case ShowcaseRoute.benchmark.rawValue:
            return benchmarkVML
        default:
            return counterVML
        }
    }

    /// All clean (non-adversarial) VML documents registered in the showcase, for automated validation tests.
    public static var allCleanDocuments: [(name: String, vml: String)] {
        [
            ("counter", counterVML),
            ("typography", typographyVML),
            ("buttonsAndMenus", buttonsAndMenusVML),
            ("forms", formsVML),
            ("indicators", indicatorsVML),
            ("layoutAndGrids", layoutAndGridsVML),
            ("collections", collectionsVML),
            ("graphicsAndEffects", graphicsAndEffectsVML),
            ("imagesAndSymbols", imagesAndSymbolsVML),
            ("navigationRoot", navigationRootVML),
            ("detail1", detail1VML),
            ("detail2", detail2VML),
            ("navigationSheet", navigationSheetVML),
            ("resiliencyLabClean", resiliencyLabCleanVML),
            ("benchmark", benchmarkVML),
        ]
    }

    // MARK: - Subtree Lookup & Mutation Builders

    /// Finds a node in `root` by its engine-assigned `FyreNodeID`.
    public static func findNode(withID targetID: FyreNodeID, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
        if root.id == targetID {
            return root
        }
        for child in root.children {
            if let match = findNode(withID: targetID, in: child) {
                return match
            }
        }
        return nil
    }

    /// Finds an element node in `root` by its exact case-sensitive `id` attribute.
    public static func findElement(withElementID elementID: String, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
        if root.kind == .element && root.attributes["id"] == elementID {
            return root
        }
        for child in root.children {
            if let match = findElement(withElementID: elementID, in: child) {
                return match
            }
        }
        return nil
    }

    /// Indexes all element nodes with an `id` attribute in a single O(N) pass.
    public static func indexElementsByID(in root: FyreSubtreeNode) -> [String: FyreSubtreeNode] {
        var index: [String: FyreSubtreeNode] = [:]
        collectElementsByID(root, into: &index)
        return index
    }

    private static func collectElementsByID(
        _ node: FyreSubtreeNode,
        into index: inout [String: FyreSubtreeNode]
    ) {
        if node.kind == .element, let elementID = node.attributes["id"] {
            index[elementID] = node
        }
        for child in node.children {
            collectElementsByID(child, into: &index)
        }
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
