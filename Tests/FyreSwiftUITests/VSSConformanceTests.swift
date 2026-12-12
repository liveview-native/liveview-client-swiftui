import Foundation
import Observation
import SwiftUI
import Synchronization
import Testing
#if canImport(CoreText)
import CoreText
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Deterministic Test Doubles & Spy Modifiers

private final class VSSMockFontFetcher: FyreFontResourceFetcher, Sendable {
    private struct State: Sendable {
        var responses: [URL: Result<FyreFontFetchResponse, any Error>] = [:]
        var fetchCounts: [URL: Int] = [:]
    }

    private let state = Mutex(State())

    init(responses: [URL: Result<FyreFontFetchResponse, any Error>] = [:]) {
        state.withLock { $0.responses = responses }
    }

    func fetchCount(for url: URL) -> Int {
        state.withLock { $0.fetchCounts[url] ?? 0 }
    }

    func fetchFontData(from url: URL, maxBytes: Int) async throws -> FyreFontFetchResponse {
        let responseResult: Result<FyreFontFetchResponse, any Error>? = state.withLock { state in
            state.fetchCounts[url, default: 0] += 1
            return state.responses[url]
        }
        guard let responseResult else {
            throw FyreFontRegistrationError.invalidHTTPStatus(404)
        }
        let response = try responseResult.get()
        if response.data.count > maxBytes {
            throw FyreFontRegistrationError.dataTooLarge(limitBytes: maxBytes)
        }
        return response
    }
}

private final class VSSMockImageFetcher: FyreImageResourceFetcher, Sendable {
    private struct State: Sendable {
        var responses: [URL: Result<FyreImageFetchResponse, any Error>] = [:]
        var fetchCounts: [URL: Int] = [:]
    }

    private let state = Mutex(State())

    init(responses: [URL: Result<FyreImageFetchResponse, any Error>] = [:]) {
        state.withLock { $0.responses = responses }
    }

    func fetchCount(for url: URL) -> Int {
        state.withLock { $0.fetchCounts[url] ?? 0 }
    }

    func fetchImageData(from url: URL, maxBytes: Int) async throws -> FyreImageFetchResponse {
        let result: Result<FyreImageFetchResponse, any Error>? = state.withLock { state in
            state.fetchCounts[url, default: 0] += 1
            return state.responses[url]
        }
        guard let result else {
            throw FyreImageLoadError.invalidHTTPStatus(404)
        }
        let response = try result.get()
        if response.data.count > maxBytes {
            throw FyreImageLoadError.responseTooLarge(limitBytes: maxBytes)
        }
        return response
    }
}

private final class VSSObservationFlag: Sendable {
    private let flag = Mutex<Bool>(false)

    var value: Bool { flag.withLock { $0 } }

    func mark() {
        flag.withLock { $0 = true }
    }
}

@MainActor
private struct VSSCacheProbeModifier: RuntimeViewModifier {
    static var baseName: String { "vssCacheProbe" }
    let instanceID = UUID()

    init(syntax: ModifierCall) throws {}

    func body(content: Content) -> some View {
        content
    }
}

@MainActor
private final class VSSShapeOrderRecorder {
    var events: [String] = []
}

@MainActor
private enum VSSShapeOrderSession {
    private static var recorders: [String: VSSShapeOrderRecorder] = [:]

    static func withRecorder(_ body: (String, VSSShapeOrderRecorder) throws -> Void) rethrows {
        let token = UUID().uuidString
        let recorder = VSSShapeOrderRecorder()
        recorders[token] = recorder
        defer { recorders.removeValue(forKey: token) }
        try body(token, recorder)
    }

    static func record(_ event: String, token: String?) {
        guard let token, let recorder = recorders[token] else { return }
        recorder.events.append(event)
    }
}

@MainActor
private struct VSSSpyShapeTrimModifier: RuntimeShapeModifier {
    static var baseName: String { "vssSpyTrim" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        VSSShapeOrderSession.record("shape:trim", token: token)
        return .shape(content.trim(from: 0, to: 0.75))
    }
}

@MainActor
private struct VSSSpyShapeFillModifier: RuntimeShapeModifier {
    static var baseName: String { "vssSpyFill" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        VSSShapeOrderSession.record("shape:fill", token: token)
        return .view(AnyView(content.fill(SwiftUI.Color.blue)))
    }
}

@MainActor
private struct VSSSpyTextOnlyModifier: RuntimeTextModifier {
    static var baseName: String { "vssTextOnly" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func textBody(content: SwiftUI.Text) -> SwiftUI.Text {
        VSSShapeOrderSession.record("text:only", token: token)
        return content.bold()
    }
}

@MainActor
private struct VSSSpyViewTagModifier: RuntimeViewModifier {
    static var baseName: String { "vssSpyView" }
    let token: String?

    init(syntax: ModifierCall) throws {
        self.token = syntax.unlabeledArgument(at: 0).flatMap { String(syntax: $0.expression) }
    }

    func body(content: Content) -> some View {
        let _ = VSSShapeOrderSession.record("view:applied", token: token)
        return content.padding(0)
    }
}

// MARK: - VSS 1.0 SwiftUI Conformance & End-to-End Test Suite

@Suite("VSS 1.0 SwiftUI Conformance, §11 Partitioning & End-to-End Rendering Tests", .serialized)
struct VSSConformanceTests {
    /// Valid 1x1 solid red PNG (67 bytes) for deterministic zero-network `<AsyncImage>` tests.
    private static let oneByOnePNGData: Data = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
    )!

    private static func loadSystemFontSample() -> Data? {
        #if canImport(CoreText)
        let candidates = ["Helvetica", "HelveticaNeue", "Arial", "Menlo", "Courier"]
        for name in candidates {
            let ctFont = CTFontCreateWithName(name as CFString, 16, nil)
            if let fontURL = CTFontCopyAttribute(ctFont, kCTFontURLAttribute) as? URL,
               fontURL.isFileURL,
               let data = try? Data(contentsOf: fontURL),
               !data.isEmpty
            {
                return data
            }
        }
        #endif
        return nil
    }

    private static func makeIsolatedTempDirectory(label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fyre-vss-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private static func waitUntil(
        maxAttempts: Int = 200,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        if condition() { return true }
        for attempt in 0..<maxAttempts {
            await Task.yield()
            if condition() { return true }
            if attempt >= 10 {
                try? await Task.sleep(for: .milliseconds(5))
                if condition() { return true }
            }
        }
        return condition()
    }

    @MainActor
    private static func findLiveNode(
        in root: FyreNode?,
        where predicate: (FyreNode) -> Bool
    ) -> FyreNode? {
        guard let root else { return nil }
        var stack: [FyreNode] = [root]
        while let node = stack.popLast() {
            if predicate(node) { return node }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    // MARK: - 1. Capability Manifest Publishing (FyreEngine.start())

    @Test("FyreEngine.start() publishes swiftui FyreDialectCapabilities and supportsModifierSignature works on MainActor and Task.detached without deadlocking")
    @MainActor
    func capabilityManifestPublishingAndDeadlockFreeProbes() async throws {
        let host = ProgrammaticMockHost()
        let registry = FyreElementRegistry.standard()
        registry.registerView("CustomSparkline") { _ in SwiftUI.EmptyView() }
        registry.registerViewModifier(VSSCacheProbeModifier.self)

        let engine = FyreEngine(host: host, registry: registry)
        #expect(host.dialectCapabilities == nil)
        #expect(host.dialectCapabilitiesUpdateCount == 0)

        try await engine.start()

        let caps = try #require(host.dialectCapabilities)
        #expect(host.dialectCapabilitiesUpdateCount == 1)
        #expect(caps.dialect == "swiftui")

        // Real registered built-in + custom views (strict case sensitivity)
        #expect(caps.supportedElements.contains("VStack"))
        #expect(caps.supportedElements.contains("HStack"))
        #expect(caps.supportedElements.contains("Text"))
        #expect(caps.supportedElements.contains("Image"))
        #expect(caps.supportedElements.contains("AsyncImage"))
        #expect(caps.supportedElements.contains("Circle"))
        #expect(caps.supportedElements.contains("Button"))
        #expect(caps.supportedElements.contains("CustomSparkline"))
        #expect(!caps.supportedElements.contains("vstack"))

        // Real registered built-in + custom modifiers
        #expect(caps.supportedModifiers.contains("padding"))
        #expect(caps.supportedModifiers.contains("foregroundStyle"))
        #expect(caps.supportedModifiers.contains("bold"))
        #expect(caps.supportedModifiers.contains("italic"))
        #expect(caps.supportedModifiers.contains("resizable"))
        #expect(caps.supportedModifiers.contains("fill"))
        #expect(caps.supportedModifiers.contains("glassEffect"))
        #expect(caps.supportedModifiers.contains("tabViewStyle"))
        #expect(caps.supportedModifiers.contains("vssCacheProbe"))

        let probe = try #require(caps.supportsModifierSignature)

        // Probe on @MainActor
        #expect(probe("padding()") == true)
        #expect(probe("padding(16)") == true)
        #expect(probe("foregroundStyle(.blue)") == true)
        #expect(probe("glassEffect()") == true)
        #expect(probe("tabViewStyle(.automatic)") == true)
        #expect(probe("vssCacheProbe()") == true)
        #expect(probe("doesNotExistModifier()") == false)
        #expect(probe("padding(notARealLabel: 999)") == false)
        #expect(probe("") == false)

        // Probe off-MainActor from a detached background Task while MainActor awaits -> MUST NOT deadlock!
        let offMainResults: (Bool, Bool, Bool, Bool, Bool, [String]?) = await Task.detached {
            let p1 = probe("padding()")
            let p2 = probe("tabViewStyle(.automatic)")
            let p3 = probe("tabViewStyle(.sidebarAdaptable)")
            let p4 = probe("glassEffect(.regular)")
            let p5 = probe("doesNotExistModifier()")

            // Also run LocalVSSEngine @supports evaluation completely off-MainActor.
            let vss = """
            @supports (element(VStack)) and (padding()) and (tabViewStyle(.automatic)) {
              VStack { padding(12); }
            }
            @supports (doesNotExistModifier()) {
              VStack { opacity(0); }
            }
            """
            let compiled = LocalVSSEngine.compile(sources: [VSSStylesheetSource(vss: vss)])
            let tree = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [FyreSubtreeNode(id: 2, kind: .element, tagName: "VStack")]
            )
            let resolved = LocalVSSEngine.resolve(
                root: tree,
                compiled: compiled,
                profile: FyreClientProfile(target: .macos, osVersion: "26.0"),
                capabilities: caps
            )
            return (p1, p2, p3, p4, p5, resolved.statementsByNodeID[2] ?? nil)
        }.value

        #expect(offMainResults.0 == true)
        #expect(offMainResults.1 == true)
        #if os(watchOS)
        #expect(offMainResults.2 == false)
        #else
        #expect(offMainResults.2 == true)
        #endif
        #expect(offMainResults.3 == true)
        #expect(offMainResults.4 == false)
        #expect(offMainResults.5 == ["padding(12)"])

        await engine.shutdown()
    }

    // MARK: - 2. NodeStore Pre-Split & Interned Style Application

    @Test("FyreNodeStore applies resetDocument resolvedStyleStatements, setResolvedStyles, setInternedStyles (with bounds safety), and preserves them across frozenSnapshot()/toFyreNode()")
    @MainActor
    func nodeStorePreSplitAndInternedStyleApplication() throws {
        let store = FyreNodeStore()

        let initialTree = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "VStack",
                    attributes: ["style": "opacity(0.25)"],
                    resolvedStyleStatements: ["padding(16)", "background(.blue)"],
                    children: [
                        FyreSubtreeNode(
                            id: 3,
                            kind: .element,
                            tagName: "Text",
                            attributes: ["style": "italic()"],
                            resolvedStyleStatements: nil,
                            children: [FyreSubtreeNode(id: 4, kind: .text, textValue: "Hello")]
                        ),
                    ]
                ),
            ]
        )

        #expect(store.apply(RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: initialTree)])) == .applied)

        let vstack = try #require(store.node(for: 2))
        let textNode = try #require(store.node(for: 3))

        #expect(vstack.resolvedStyleStatements == ["padding(16)", "background(.blue)"])
        #expect(vstack.hasEffectiveStyle == true)
        #expect(vstack.effectiveStyleDescription == "padding(16); background(.blue)")
        #expect(textNode.resolvedStyleStatements == nil)
        #expect(textNode.hasEffectiveStyle == true)
        #expect(textNode.effectiveStyleDescription == "italic()")

        // Frozen snapshot + toFyreNode() round-trip preserves resolvedStyleStatements cleanly.
        let snapshot1 = vstack.frozenSnapshot()
        #expect(snapshot1.resolvedStyleStatements == ["padding(16)", "background(.blue)"])
        #expect(snapshot1.children.first?.resolvedStyleStatements == nil)
        let reconstructed = snapshot1.toFyreNode()
        #expect(reconstructed.resolvedStyleStatements == ["padding(16)", "background(.blue)"])
        #expect(reconstructed.children.first?.resolvedStyleStatements == nil)

        // Observable invalidation on .setResolvedStyles
        let observedChange = VSSObservationFlag()
        withObservationTracking {
            _ = vstack.resolvedStyleStatements
        } onChange: {
            observedChange.mark()
        }

        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.setResolvedStyles(nodeID: 2, statements: ["padding(8)"])]
                )
            ) == .applied
        )
        #expect(observedChange.value == true)
        #expect(vstack.resolvedStyleStatements == ["padding(8)"])

        let snapshot2 = vstack.frozenSnapshot()
        #expect(snapshot1 != snapshot2)

        // .setInternedStyles with RenderCommit.styleTable + out-of-bounds index safety (negative & >= count skipped)
        let internedCommit = RenderCommit(
            tabID: 1,
            sequence: 3,
            ops: [
                .setInternedStyles(nodeID: 2, indices: [0, 2]),
                .setInternedStyles(nodeID: 3, indices: [-1, 1, 99, 2]),
                .setInternedStyles(nodeID: 9999, indices: [0]),
            ],
            styleTable: ["padding(24)", "bold()", "opacity(0.9)"]
        )
        #expect(store.apply(internedCommit) == .applied)
        #expect(vstack.resolvedStyleStatements == ["padding(24)", "opacity(0.9)"])
        #expect(textNode.resolvedStyleStatements == ["bold()", "opacity(0.9)"])

        // Empty resolvedStyleStatements `[]` (e.g. after `reset;`) takes precedence over raw `node.style`!
        let parser = ModifierParser(registry: .standard())
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 4,
                    ops: [.setResolvedStyles(nodeID: 2, statements: [])]
                )
            ) == .applied
        )
        #expect(vstack.hasEffectiveStyle == false)
        #expect(parser.parse(for: vstack).modifiers.isEmpty)

        // Clearing resolvedStyleStatements to `nil` falls back cleanly to raw `node.style` (`opacity(0.25)`).
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 5,
                    ops: [.setResolvedStyles(nodeID: 2, statements: nil)]
                )
            ) == .applied
        )
        #expect(vstack.hasEffectiveStyle == true)
        let fallbackParsed = parser.parse(for: vstack)
        #expect(fallbackParsed.modifiers.map(\.name) == ["opacity"])
    }

    // MARK: - 3. O(1) Per-Statement LRU Caching (ModifierParser.parse(statements:))

    @Test("ModifierParser.parse(statements:) caches per unique statement across 50 nodes with bounded cacheCount and reuses parsed instances")
    @MainActor
    func perStatementLRUCachingAcrossFiftyNodes() throws {
        let registry = FyreElementRegistry.standard()
        registry.registerViewModifier(VSSCacheProbeModifier.self)
        let parser = ModifierParser(registry: registry)
        #expect(parser.cacheCount == 0)

        let sharedStatements = [
            "padding(16)",
            "vssCacheProbe()",
            "opacity(0.95)",
        ]

        var probeInstanceIDs: Set<UUID> = []
        for idx in 1...50 {
            let node = FyreNode(
                id: FyreNodeID(idx),
                kind: .element,
                tagName: "VStack",
                resolvedStyleStatements: sharedStatements
            )
            let parsed = parser.parse(for: node)
            #expect(!parsed.hasIssues)
            #expect(parsed.allowsCrossStatementContextPartitioning == true)
            #expect(parsed.modifiers.map(\.name) == ["padding", "vssCacheProbe", "opacity"])
            #expect(parsed.modifiers.map(\.statementIndex) == [0, 1, 2])

            let spy = try #require(parsed.modifiers[1].viewModifier?.modifier as? VSSCacheProbeModifier)
            probeInstanceIDs.insert(spy.instanceID)
        }

        // Cache holds ONLY the 3 unique statements — NOT 50 combined strings!
        #expect(parser.cacheCount == 3)
        // All 50 nodes received the exact same cached VSSCacheProbeModifier instance.
        #expect(probeInstanceIDs.count == 1)

        // Adding a 4th unique statement in varied combinations grows cacheCount by exactly 1.
        for idx in 51...60 {
            let stmts = (idx % 2 == 0)
                ? ["padding(16)", "cornerRadius(12)", "vssCacheProbe()"]
                : ["cornerRadius(12)", "padding(16)"]
            let parsed = parser.parse(statements: stmts)
            #expect(!parsed.hasIssues)
        }
        #expect(parser.cacheCount == 4)
    }

    // MARK: - 4. VSS 1.0 §11 SwiftUI Cross-Statement Context-Specific Modifier Partitioning

    @Test("§11 Cross-statement partitioning on <Text> applies bold() + italic() to Text and padding(8) as ViewModifier with ZERO FYRE-MOD-003 warnings")
    @MainActor
    func section11TextCrossStatementPartitioningAndNegativeGuard() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var diagnostics: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { diagnostics.append($0) }
            defer { FyreDiagnostics.removeObserver(token) }

            let registry = FyreElementRegistry.standard()
            registry.registerTextModifier(VSSSpyTextOnlyModifier.self)
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host, registry: registry)
            let session = try await engine.openTab()
            let parser = engine.modifierParser

            // Positive case 1: separate pre-split statements `["padding(8)", "bold()", "italic()"]`.
            // Cross-statement partitioning lifts bold() + italic() directly onto SwiftUI.Text while
            // keeping padding(8) as the sole ViewModifier with ZERO FYRE-MOD-003 warnings.
            let textNode = FyreNode(
                id: 10,
                kind: .element,
                tagName: "Text",
                resolvedStyleStatements: ["padding(8)", "bold()", "italic()"],
                children: [FyreNode(id: 11, kind: .text, textValue: "Partitioned Text")]
            )
            let parsed = parser.parse(for: textNode)
            #expect(parsed.allowsCrossStatementContextPartitioning == true)
            #expect(!parsed.hasIssues)

            let (_, viewMods) = parsed.applyToText(SwiftUI.Text("Partitioned Text"))
            #expect(viewMods.modifiers.count == 1)
            #expect(viewMods.modifiers.first?.modifier is PaddingModifier)

            // Live render via NodeView + ImageRenderer produces non-nil cgImage and ZERO FYRE-MOD-003 warnings.
            let renderer = ImageRenderer(
                content: NodeView(node: textNode)
                    .fyreSessionEnvironment(session)
                    .frame(width: 200, height: 60)
            )
            #expect(renderer.cgImage != nil)
            await Task.yield()
            #expect(diagnostics.filter { $0.code == "FYRE-MOD-003" }.isEmpty)
            #expect(session.debugDiagnostics.isEmpty)

            // Positive case 2: strict Text-only modifier (no RuntimeViewModifier conformance) in a later statement
            // is lifted onto SwiftUI.Text and executed with ZERO FYRE-MOD-003 warnings.
            VSSShapeOrderSession.withRecorder { spyToken, recorder in
                let parsedTextOnly = parser.parse(statements: [
                    "padding(8)",
                    #"vssTextOnly("\#(spyToken)")"#,
                ])
                let (_, liftedViewMods) = parsedTextOnly.applyToText(SwiftUI.Text("Text Only Lifted"))
                #expect(liftedViewMods.modifiers.count == 1)
                #expect(liftedViewMods.modifiers.first?.modifier is PaddingModifier)
                #expect(recorder.events == ["text:only"])
            }
            await Task.yield()
            #expect(diagnostics.filter { $0.code == "FYRE-MOD-003" }.isEmpty)

            // Negative guard 1 (§11 strict intra-statement ordering for built-in dual Text/View modifiers):
            // A SINGLE statement `"padding(8).bold()"` does NOT lift bold() onto SwiftUI.Text!
            let singleStmtNode = FyreNode(
                id: 12,
                kind: .element,
                tagName: "Text",
                resolvedStyleStatements: ["padding(8).bold()"],
                children: [FyreNode(id: 13, kind: .text, textValue: "Single Statement")]
            )
            let singleStmtParsed = parser.parse(for: singleStmtNode)
            #expect(singleStmtParsed.allowsCrossStatementContextPartitioning == false)
            let (_, singleStmtViewMods) = singleStmtParsed.applyToText(SwiftUI.Text("Single Statement"))
            #expect(singleStmtViewMods.modifiers.count == 2)
            #expect(singleStmtViewMods.modifiers[0].modifier is PaddingModifier)
            #expect(singleStmtViewMods.modifiers[1].modifier is BoldModifier)

            // Negative guard 2 (§11 strict intra-statement ordering for Text-only modifiers):
            // A SINGLE statement `"padding(8).vssTextOnly(...)"` MUST emit FYRE-MOD-003 and skip vssTextOnly!
            VSSShapeOrderSession.withRecorder { spyToken, recorder in
                let badSingleParsed = parser.parse(#"padding(8).vssTextOnly("\#(spyToken)")"#)
                let (_, badViewMods) = badSingleParsed.applyToText(SwiftUI.Text("Bad Single Statement"))
                #expect(badViewMods.modifiers.count == 1)
                #expect(recorder.events.isEmpty)
            }
            let sawSingleStmtMod003 = await Self.waitUntil {
                diagnostics.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("vssTextOnly") }
            }
            #expect(sawSingleStmtMod003 == true)

            // Negative guard 3: intra-statement violation INSIDE a multi-statement array STILL emits FYRE-MOD-003 and skips!
            diagnostics.removeAll()
            FyreDiagnostics.resetDeduplication()
            VSSShapeOrderSession.withRecorder { spyToken, recorder in
                let mixedStatements = parser.parse(statements: [
                    "opacity(0.9)",
                    #"padding(8).vssTextOnly("\#(spyToken)")"#,
                ])
                #expect(mixedStatements.allowsCrossStatementContextPartitioning == true)
                let (_, mixedViewMods) = mixedStatements.applyToText(SwiftUI.Text("Mixed"))
                #expect(mixedViewMods.modifiers.count == 2)
                #expect(recorder.events.isEmpty)
            }
            let sawMixedMod003 = await Self.waitUntil {
                diagnostics.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("vssTextOnly") }
            }
            #expect(sawMixedMod003 == true)

            await engine.shutdown()
        }
    }

    @Test("§11 Cross-statement partitioning on <Image> and <AsyncImage> applies resizable() to Image and frame(...) as ViewModifier with ZERO FYRE-MOD-003 warnings")
    @MainActor
    func section11ImageAndAsyncImagePartitioningAndNegativeGuard() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var diagnostics: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { diagnostics.append($0) }
            defer { FyreDiagnostics.removeObserver(token) }

            let assetURL = try #require(URL(string: "https://assets.example.com/icon.png"))
            let imageFetcher = VSSMockImageFetcher(
                responses: [
                    assetURL: .success(
                        FyreImageFetchResponse(data: Self.oneByOnePNGData, mimeType: "image/png", statusCode: 200)
                    ),
                ]
            )
            let host = ProgrammaticMockHost()
            host.imageResourceFetcher = imageFetcher
            let engine = FyreEngine(host: host)
            let session = try await engine.openTab()
            let parser = engine.modifierParser

            // Pre-warm FyreImageLoader cache with the deterministic mock PNG (zero live network).
            _ = try await engine.imageLoader.loadImage(from: assetURL)
            #expect(imageFetcher.fetchCount(for: assetURL) == 1)

            // 1. <Image> with merged multi-statement styles `["frame(width: 48, height: 48)", "resizable()"]`.
            let imageNode = FyreNode(
                id: 20,
                kind: .element,
                tagName: "Image",
                attributes: ["systemName": "star.fill"],
                resolvedStyleStatements: ["frame(width: 48, height: 48)", "resizable()"]
            )
            let parsedImage = parser.parse(for: imageNode)
            let imageSplit = parsedImage.splitImageAndViewModifiers(
                node: imageNode,
                session: session,
                elementName: "<Image>"
            )
            #expect(imageSplit.imageModifiers.count == 1)
            #expect(imageSplit.viewModifiers.modifiers.count == 1)
            #expect(imageSplit.viewModifiers.modifiers.first?.modifier is FrameModifier)
            #expect(diagnostics.isEmpty)

            let imageRenderer = ImageRenderer(
                content: NodeView(node: imageNode)
                    .fyreSessionEnvironment(session)
                    .frame(width: 80, height: 80)
            )
            #expect(imageRenderer.cgImage != nil)
            #expect(diagnostics.filter { $0.code == "FYRE-MOD-003" }.isEmpty)

            // 2. <AsyncImage> with merged multi-statement styles `["frame(width: 48, height: 48)", "resizable()"]`.
            let asyncImageNode = FyreNode(
                id: 21,
                kind: .element,
                tagName: "AsyncImage",
                attributes: ["url": assetURL.absoluteString],
                resolvedStyleStatements: ["frame(width: 48, height: 48)", "resizable()"]
            )
            let parsedAsync = parser.parse(for: asyncImageNode)
            let asyncSplit = parsedAsync.splitImageAndViewModifiers(
                node: asyncImageNode,
                session: session,
                elementName: "<AsyncImage>"
            )
            #expect(asyncSplit.imageModifiers.count == 1)
            #expect(asyncSplit.viewModifiers.modifiers.count == 1)

            let asyncRenderer = ImageRenderer(
                content: NodeView(node: asyncImageNode)
                    .fyreSessionEnvironment(session)
                    .frame(width: 80, height: 80)
            )
            #expect(asyncRenderer.cgImage != nil)
            await Task.yield()
            #expect(diagnostics.filter { $0.code == "FYRE-MOD-003" }.isEmpty)

            // 3. Negative guard: single statement `"frame(width: 48, height: 48).resizable()"` MUST emit FYRE-MOD-003!
            let badImageParsed = parser.parse("frame(width: 48, height: 48).resizable()")
            let badSplit = badImageParsed.splitImageAndViewModifiers(
                node: imageNode,
                session: session,
                elementName: "<Image>"
            )
            #expect(badSplit.imageModifiers.isEmpty)
            #expect(badSplit.viewModifiers.modifiers.count == 1)
            let sawResizableMod003 = await Self.waitUntil {
                diagnostics.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("resizable") }
            }
            #expect(sawResizableMod003 == true)

            // 4. Negative guard: intra-statement violation INSIDE a multi-statement array ALSO emits FYRE-MOD-003!
            diagnostics.removeAll()
            FyreDiagnostics.resetDeduplication()
            let badMultiImageParsed = parser.parse(statements: ["opacity(0.9)", "frame(width: 48, height: 48).resizable()"])
            let badMultiSplit = badMultiImageParsed.splitImageAndViewModifiers(
                node: imageNode,
                session: session,
                elementName: "<Image>"
            )
            #expect(badMultiSplit.imageModifiers.isEmpty)
            #expect(badMultiSplit.viewModifiers.modifiers.count == 2)
            let sawMultiResizableMod003 = await Self.waitUntil {
                diagnostics.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("resizable") }
            }
            #expect(sawMultiResizableMod003 == true)

            await engine.shutdown()
        }
    }

    @Test("§11 Cross-statement partitioning on <Circle> applies fill(.blue) to Shape and padding(6) as ViewModifier with ZERO FYRE-MOD-003 warnings")
    @MainActor
    func section11ShapePartitioningAndNegativeGuard() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var diagnostics: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { diagnostics.append($0) }
            defer { FyreDiagnostics.removeObserver(token) }

            let registry = FyreElementRegistry.standard()
            registry.registerShapeModifier(VSSSpyShapeTrimModifier.self)
            registry.registerShapeModifier(VSSSpyShapeFillModifier.self)
            registry.registerViewModifier(VSSSpyViewTagModifier.self)

            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host, registry: registry)
            let session = try await engine.openTab()
            let parser = engine.modifierParser

            // 1. Spy verification: shape modifiers from later statements execute on Shape BEFORE view modifiers.
            VSSShapeOrderSession.withRecorder { spyToken, recorder in
                let parsedSpy = parser.parse(statements: [
                    #"vssSpyView("\#(spyToken)")"#,
                    #"vssSpyTrim("\#(spyToken)")"#,
                    #"vssSpyFill("\#(spyToken)")"#,
                ])
                let view = parsedSpy.applyToShape(SwiftUI.Circle())
                let spyRenderer = ImageRenderer(content: view.frame(width: 40, height: 40))
                #expect(spyRenderer.cgImage != nil)
                #expect(recorder.events == ["shape:trim", "shape:fill", "view:applied"])
            }
            #expect(diagnostics.isEmpty)

            // 2. Real <Circle> node with `["padding(6)", "fill(.blue)"]` via NodeView + ImageRenderer.
            let circleNode = FyreNode(
                id: 30,
                kind: .element,
                tagName: "Circle",
                resolvedStyleStatements: ["padding(6)", "fill(.blue)"]
            )
            let circleRenderer = ImageRenderer(
                content: NodeView(node: circleNode)
                    .fyreSessionEnvironment(session)
                    .frame(width: 60, height: 60)
            )
            #expect(circleRenderer.cgImage != nil)
            await Task.yield()
            #expect(diagnostics.filter { $0.code == "FYRE-MOD-003" }.isEmpty)

            // 3. Negative guard: single statement `"padding(6).fill(.blue)"` MUST emit FYRE-MOD-003!
            let badShapeParsed = parser.parse("padding(6).fill(.blue)")
            _ = badShapeParsed.applyToShape(SwiftUI.Circle())
            let sawFillMod003 = await Self.waitUntil {
                diagnostics.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("fill") }
            }
            #expect(sawFillMod003 == true)

            // 4. Terminal shape barrier stays sticky across statements (`fill` converts Shape -> View, so later `trim` warns).
            diagnostics.removeAll()
            FyreDiagnostics.resetDeduplication()
            let postTerminalParsed = parser.parse(statements: ["fill(.blue)", "trim(from: 0, to: 0.5)"])
            _ = postTerminalParsed.applyToShape(SwiftUI.Circle())
            let sawTrimMod003 = await Self.waitUntil {
                diagnostics.contains { $0.code == "FYRE-MOD-003" && $0.message.contains("trim") }
            }
            #expect(sawTrimMod003 == true)

            await engine.shutdown()
        }
    }

    // MARK: - 5. End-to-End Live Rendering via FyreEngine + LocalVMLMockHost + FyreView

    @Test("End-to-end VSS 1.0 rendering with @import, inline <style>, @media dark, @supports, @font-face, var(), attr(), reset;, and live mutations renders with zero diagnostics")
    @MainActor
    func endToEndLiveRenderingAndReactiveMutations() async throws {
        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var observedDiagnostics: [FyreDiagnosticEvent] = []
            let diagToken = FyreDiagnostics.addObserver { observedDiagnostics.append($0) }
            defer { FyreDiagnostics.removeObserver(diagToken) }

            let tempDir = try Self.makeIsolatedTempDirectory(label: "e2e-fonts")
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let fontURL = try #require(URL(string: "https://cdn.example.com/BrandDisplay-Bold.ttf"))
            let sampleFontData = try #require(
                Self.loadSystemFontSample(),
                "Expected CoreText system font sample for zero-network @font-face verification"
            )
            let mockFontFetcher = VSSMockFontFetcher(
                responses: [
                    fontURL: .success(
                        FyreFontFetchResponse(data: sampleFontData, mimeType: "font/ttf", statusCode: 200)
                    ),
                ]
            )
            let fontRegistry = FyreFontRegistry(
                fetcher: mockFontFetcher,
                cacheConfiguration: FyreFontCacheConfiguration(cacheDirectory: tempDir)
            )

            let host = LocalVMLMockHost()
            host.fontResourceFetcher = mockFontFetcher

            let lightProfile = FyreClientProfile(target: .macos, osVersion: "26.0", colorScheme: .light)
            let darkProfile = FyreClientProfile(target: .macos, osVersion: "26.0", colorScheme: .dark)
            await host.setClientProfile(lightProfile)

            // Shared token sheet (`text/vss`) imported by `/styles/app.vss`
            let tokensVSS = """
            @font-face {
              font-family: "BrandDisplay";
              src: url("https://cdn.example.com/BrandDisplay-Bold.woff2") format("woff2"),
                   url("https://cdn.example.com/BrandDisplay-Bold.ttf") format("truetype");
              font-weight: 700;
              font-style: normal;
              font-display: swap;
            }
            :root {
              --card-pad: 16;
              --surface: #ffffff;
              --brand: #2563eb;
            }
            @media (prefers-color-scheme: dark) {
              :root {
                --surface: #111827;
                --brand: #60a5fa;
              }
            }
            """

            // Dialect stylesheet (`text/swiftui+vss`) exercising @import, @layer, @supports, var(), attr(), reset;, and §11 partitioning
            let appVSS = """
            @layer tokens, base, components, utilities;
            @import url("./tokens.vss") layer(tokens);

            @layer base {
              Button {
                padding(20);
                background(.gray);
              }
              .padded {
                padding(8);
              }
            }

            @layer components {
              .card {
                padding(var(--card-pad, 16));
                background(var(--surface));
              }
              .card.compact {
                --card-pad: 8;
              }
              Text.headline {
                font(.custom("BrandDisplay", size: 22));
                bold();
                foregroundStyle(var(--brand));
              }
              .badge {
                padding(attr(data-pad type(<number>), 6));
                background(var(--brand));
              }
              .icon-box {
                frame(width: 24, height: 24);
              }
              Image.icon-box {
                resizable();
              }
              @supports (padding()) and (element(VStack)) {
                .supported-box {
                  opacity(0.98);
                }
              }
            }

            @layer utilities {
              .unstyled {
                reset;
                buttonStyle(.plain);
              }
            }
            """

            let dashboardVML = """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <link rel="stylesheet" type="text/swiftui+vss" href="/styles/app.vss"/>
                <style type="text/swiftui+vss">
                  .dot { fill(.blue); }
                </style>
              </head>
              <body>
                <VStack id="card" class="card supported-box" spacing="8">
                  <Text id="headline" class="padded headline">Quarterly Report</Text>
                  <HStack spacing="6">
                    <Image id="icon" class="icon-box" systemName="star.fill"/>
                    <Circle id="dot" class="padded dot"/>
                    <Text id="badge" class="badge" data-pad="10">LIVE</Text>
                  </HStack>
                  <Button id="plainBtn" class="unstyled">Dismiss</Button>
                </VStack>
              </body>
            </vml>
            """

            host.registerStylesheet("/styles/tokens.vss", vss: tokensVSS, contentType: "text/vss")
            host.registerStylesheet("/styles/app.vss", vss: appVSS, contentType: "text/swiftui+vss")
            host.registerRoute("/dashboard", vml: dashboardVML)

            let engine = FyreEngine(host: host, fontRegistry: fontRegistry)
            let dashboardURL = try #require(URL(string: "https://app.example.com/dashboard"))
            let session = try await engine.openTab(url: dashboardURL)

            let loaded = await Self.waitUntil {
                session.hasRenderedBody && session.connectionState == .connected
            }
            #expect(loaded == true)

            // Wait for asynchronous @font-face fetch & CoreText registration via mock fetcher (zero live network).
            let fontLoaded = await Self.waitUntil {
                mockFontFetcher.fetchCount(for: fontURL) == 1
                    && fontRegistry.loadState(for: "BrandDisplay") == .loaded
            }
            #expect(fontLoaded == true)
            #expect(fontRegistry.isRegistered(familyName: "BrandDisplay") == true)
            #expect(fontRegistry.resolveCustomFont(family: "BrandDisplay", weight: .bold).matchedAlias == true)

            // Verify initial resolved VSS statements in light mode.
            let cardNode = try #require(Self.findLiveNode(in: session.store.root) { $0.explicitID == "card" })
            let headlineNode = try #require(Self.findLiveNode(in: session.store.root) { $0.explicitID == "headline" })
            let iconNode = try #require(Self.findLiveNode(in: session.store.root) { $0.explicitID == "icon" })
            let dotNode = try #require(Self.findLiveNode(in: session.store.root) { $0.explicitID == "dot" })
            let badgeNode = try #require(Self.findLiveNode(in: session.store.root) { $0.explicitID == "badge" })
            let plainBtnNode = try #require(Self.findLiveNode(in: session.store.root) { $0.explicitID == "plainBtn" })

            #expect(cardNode.resolvedStyleStatements == [
                "padding(16)",
                "background(#ffffff)",
                "opacity(0.98)",
            ])
            #expect(headlineNode.resolvedStyleStatements == [
                "padding(8)",
                #"font(.custom("BrandDisplay", size: 22))"#,
                "bold()",
                "foregroundStyle(#2563eb)",
            ])
            #expect(iconNode.resolvedStyleStatements == [
                "frame(width: 24, height: 24)",
                "resizable()",
            ])
            #expect(dotNode.resolvedStyleStatements == [
                "padding(8)",
                "fill(.blue)",
            ])
            #expect(badgeNode.resolvedStyleStatements == [
                "padding(10)",
                "background(#2563eb)",
            ])
            #expect(plainBtnNode.resolvedStyleStatements == [
                "buttonStyle(.plain)",
            ])

            // Render initial FyreView via ImageRenderer -> non-nil cgImage and ZERO diagnostics!
            let lightRenderer = ImageRenderer(
                content: FyreView(session: session).frame(width: 400, height: 300)
            )
            #expect(lightRenderer.cgImage != nil)
            await Task.yield()
            #expect(session.debugDiagnostics.isEmpty)
            #expect(observedDiagnostics.isEmpty)

            // Live mutation 1: Switch profile light -> dark via FyreEngine.setClientProfile(_:).
            engine.setClientProfile(darkProfile)
            let switchedToDark = await Self.waitUntil {
                cardNode.resolvedStyleStatements?.contains("background(#111827)") == true
            }
            #expect(switchedToDark == true)
            #expect(headlineNode.resolvedStyleStatements?.contains("foregroundStyle(#60a5fa)") == true)
            #expect(badgeNode.resolvedStyleStatements == ["padding(10)", "background(#60a5fa)"])

            // Live mutation 2: Add `.compact` class to `#card` -> `--card-pad` becomes 8 without duplicating padding().
            host.emitOps(
                tabID: session.id,
                ops: [.setAttribute(nodeID: cardNode.id, name: "class", value: "card compact supported-box")]
            )
            let becameCompact = await Self.waitUntil {
                cardNode.resolvedStyleStatements == ["padding(8)", "background(#111827)", "opacity(0.98)"]
            }
            #expect(becameCompact == true)

            // Live mutation 3: Update `data-pad` on `#badge` -> attr() recomputes padding(18).
            host.emitOps(
                tabID: session.id,
                ops: [.setAttribute(nodeID: badgeNode.id, name: "data-pad", value: "18")]
            )
            let updatedBadge = await Self.waitUntil {
                badgeNode.resolvedStyleStatements == ["padding(18)", "background(#60a5fa)"]
            }
            #expect(updatedBadge == true)

            // Re-render mutated FyreView via ImageRenderer -> non-nil cgImage and ZERO diagnostics!
            let darkRenderer = ImageRenderer(
                content: FyreView(session: session).frame(width: 400, height: 300)
            )
            #expect(darkRenderer.cgImage != nil)
            await Task.yield()
            #expect(session.debugDiagnostics.isEmpty)
            #expect(observedDiagnostics.isEmpty)

            await engine.shutdown()
        }
    }
}
