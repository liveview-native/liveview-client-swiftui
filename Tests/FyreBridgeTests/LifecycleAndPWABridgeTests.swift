import Foundation
import Synchronization
import Testing
@testable import FyreBridge

private final class RichBridgeDelegate: FyreHostDelegate, Sendable {
    enum TimelineEvent: Sendable, Equatable {
        case commit(UInt64)
        case navigation(URL)
        case connectionState(FyreTabID, FyreConnectionState)
        case failure(FyreTabID, FyreNavigationFailure)
    }

    private struct State: Sendable {
        var commits: [RenderCommit] = []
        var navigations: [FyreNavigationEvent] = []
        var connectionStates: [(FyreTabID, FyreConnectionState)] = []
        var failures: [(FyreTabID, FyreNavigationFailure)] = []
        var legacyFailures: [(FyreTabID, URL, String)] = []
        var timeline: [TimelineEvent] = []
    }

    private let state = Mutex(State())

    var commits: [RenderCommit] { state.withLock { $0.commits } }
    var navigations: [FyreNavigationEvent] { state.withLock { $0.navigations } }
    var connectionStates: [(FyreTabID, FyreConnectionState)] { state.withLock { $0.connectionStates } }
    var failures: [(FyreTabID, FyreNavigationFailure)] { state.withLock { $0.failures } }
    var legacyFailures: [(FyreTabID, URL, String)] { state.withLock { $0.legacyFailures } }
    var timeline: [TimelineEvent] { state.withLock { $0.timeline } }

    func hostDidEmitCommit(_ commit: RenderCommit) {
        state.withLock {
            $0.commits.append(commit)
            $0.timeline.append(.commit(commit.sequence))
        }
    }

    func hostDidEmitNavigation(_ event: FyreNavigationEvent) {
        state.withLock {
            $0.navigations.append(event)
            $0.timeline.append(.navigation(event.url))
        }
    }

    func hostDidRequestDialog(_ request: FyreDialogRequest) {}
    func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {}

    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {
        state.withLock {
            $0.legacyFailures.append((tabID, url, errorDescription))
        }
    }

    func hostDidFailNavigation(tabID: FyreTabID, failure: FyreNavigationFailure) {
        state.withLock {
            $0.failures.append((tabID, failure))
            $0.timeline.append(.failure(tabID, failure))
        }
    }

    func hostDidChangeConnectionState(tabID: FyreTabID, state connectionState: FyreConnectionState) {
        state.withLock {
            $0.connectionStates.append((tabID, connectionState))
            $0.timeline.append(.connectionState(tabID, connectionState))
        }
    }
}

private final class LegacyOnlyDelegate: FyreHostDelegate, Sendable {
    struct Entry: Sendable, Equatable {
        let tabID: FyreTabID
        let url: URL
        let errorDescription: String
    }

    private let failuresStorage = Mutex<[Entry]>([])
    var failures: [Entry] { failuresStorage.withLock { $0 } }

    func hostDidEmitCommit(_ commit: RenderCommit) {}
    func hostDidEmitNavigation(_ event: FyreNavigationEvent) {}
    func hostDidRequestDialog(_ request: FyreDialogRequest) {}
    func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {}

    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {
        failuresStorage.withLock {
            $0.append(Entry(tabID: tabID, url: url, errorDescription: errorDescription))
        }
    }
}

@Suite("VML §3.1/§3.3 Lifecycle, Serializer & PWA Bridge Foundation Tests")
struct LifecycleAndPWABridgeTests {
    // MARK: - Core Types & Default Protocol Extensions

    @Test("Lifecycle template kinds, presentations, connection states, and reachability types satisfy contracts")
    func coreLifecycleAndReachabilityTypes() throws {
        #expect(FyreLifecycleTemplateKind.allCases == [.launch, .connecting, .disconnected, .error])
        #expect(FyreLifecyclePresentation.allCases == [.automatic, .overlay, .replace])

        // Codable round-trip
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let encodedKinds = try encoder.encode(FyreLifecycleTemplateKind.allCases)
        let decodedKinds = try decoder.decode([FyreLifecycleTemplateKind].self, from: encodedKinds)
        #expect(decodedKinds == FyreLifecycleTemplateKind.allCases)

        let encodedPres = try encoder.encode(FyreLifecyclePresentation.allCases)
        let decodedPres = try decoder.decode([FyreLifecyclePresentation].self, from: encodedPres)
        #expect(decodedPres == FyreLifecyclePresentation.allCases)

        // FyreConnectionState.lifecycleTemplateKind mapping
        let url = try #require(URL(string: "https://fyre.local/app"))
        let failure = FyreNavigationFailure(url: url, message: "Timeout", statusCode: 504, isOffline: false)
        #expect(FyreConnectionState.launch.lifecycleTemplateKind == .launch)
        #expect(FyreConnectionState.connecting.lifecycleTemplateKind == .connecting)
        #expect(FyreConnectionState.connected.lifecycleTemplateKind == nil)
        #expect(FyreConnectionState.disconnected().lifecycleTemplateKind == .disconnected)
        #expect(FyreConnectionState.disconnected(reason: "Socket closed").lifecycleTemplateKind == .disconnected)
        #expect(FyreConnectionState.error(failure).lifecycleTemplateKind == .error)

        // Default initializers
        let defaultFailure = FyreNavigationFailure(url: url, message: "Oops")
        #expect(defaultFailure.statusCode == nil)
        #expect(defaultFailure.isOffline == false)

        let defaultReachability = FyreReachabilityState(isConnected: true)
        #expect(defaultReachability.isConnected == true)
        #expect(defaultReachability.isExpensive == false)
        #expect(defaultReachability.isConstrained == false)
        #expect(defaultReachability.interfaceKind == "other")
    }

    // MARK: - VML §3.1 Safe <!doctype ...> Preamble

    @Test("LocalVMLParser accepts safe leading <!doctype swiftui+vml> and <!doctype vml> with accurate error line numbers")
    func safeLeadingDoctypeAcceptedAndLineNumbersPreserved() throws {
        let acceptedCases: [String] = [
            "<!doctype swiftui+vml><VStack><Text>One</Text></VStack>",
            "<!DOCTYPE swiftui+vml>\n<VStack><Text>Two</Text></VStack>",
            "<!DocType   SwiftUI+VML   >\n<VStack><Text>Three</Text></VStack>",
            "<!doctype vml><VStack><Text>Four</Text></VStack>",
            "<!DOCTYPE VML>\n<VStack><Text>Five</Text></VStack>",
            "\u{FEFF}<!doctype swiftui+vml>\n<VStack><Text>BOM</Text></VStack>",
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!doctype swiftui+vml>\n<VStack><Text>XMLDecl</Text></VStack>",
            "<!-- leading comment -->\n<!doctype vml>\n<VStack><Text>Commented</Text></VStack>",
            "<!-- <!doctype swiftui+vml> -->\n<!doctype swiftui+vml>\n<VStack><Text>CommentPlusReal</Text></VStack>",
            "<!doctype\n  swiftui+vml\n>\n<VStack><Text>Multiline</Text></VStack>",
        ]

        for vml in acceptedCases {
            var nextID: FyreNodeID = 1
            let doc = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
            #expect(doc.kind == .document)
            let vstack = try #require(doc.children.first(where: { $0.kind == .element }))
            #expect(vstack.tagName == "VStack")
            #expect(nextID > 1)
        }

        // Verify single-line doctype preserves line numbers on subsequent XML errors.
        var cursorSingle: FyreNodeID = 10
        do {
            _ = try LocalVMLParser.parse(
                "<!doctype swiftui+vml>\n<VStack>\n  <Text>Mismatch</VStack>",
                startingNodeID: &cursorSingle
            )
            Issue.record("Expected XML parse error for mismatched tag")
        } catch let LocalVMLParseError.xmlParseError(_, line, _) {
            #expect(line == 3)
        }
        #expect(cursorSingle == 10)

        // Verify multi-line doctype preserves line numbers on subsequent XML errors.
        var cursorMulti: FyreNodeID = 20
        do {
            _ = try LocalVMLParser.parse(
                "<!doctype\n  swiftui+vml\n>\n<VStack>\n  <Text>Broken</VStack>",
                startingNodeID: &cursorMulti
            )
            Issue.record("Expected XML parse error for mismatched tag after multiline doctype")
        } catch let LocalVMLParseError.xmlParseError(_, line, _) {
            #expect(line == 5)
        }
        #expect(cursorMulti == 20)
    }

    @Test("LocalVMLParser strictly rejects unsafe DOCTYPEs, subsets, SYSTEM/PUBLIC, non-VML names, duplicates, and entities")
    func unsafeDoctypesAndDTDDeclarationsStrictlyRejected() throws {
        let rejectedPayloads: [String] = [
            #"<!DOCTYPE foo [<!ENTITY lol "lol">]><VStack><Text>&lol;</Text></VStack>"#,
            #"<!DOCTYPE swiftui+vml [<!ENTITY xxe "boom">]><VStack/>"#,
            #"<!DOCTYPE swiftui+vml []><VStack/>"#,
            #"<!DOCTYPE swiftui+vml SYSTEM "http://example.com/vml.dtd"><VStack/>"#,
            #"<!DOCTYPE swiftui+vml PUBLIC "-//W3C//DTD VML//EN" "http://example.com/vml.dtd"><VStack/>"#,
            #"<!DOCTYPE vml "quoted"><VStack/>"#,
            #"<!DOCTYPE vml 'quoted'><VStack/>"#,
            #"<!DOCTYPE swiftui+vml extra><VStack/>"#,
            #"<!DOCTYPE swiftui+vml/><VStack/>"#,
            #"<!DOCTYPE html><VStack/>"#,
            #"<!DOCTYPE vml2><VStack/>"#,
            #"<!DOCTYPE root><VStack/>"#,
            #"<!doctype><VStack/>"#,
            #"<!doctype[><VStack/>"#,
            #"<!ENTITY x "y"><VStack/>"#,
            #"<!ATTLIST VStack evil CDATA "x"><VStack/>"#,
            #"<!ELEMENT VStack ANY><VStack/>"#,
            #"<!NOTATION gif SYSTEM "image/gif"><VStack/>"#,
            #"<!doctype swiftui+vml><!doctype swiftui+vml><VStack/>"#,
            #"<!doctype swiftui+vml><!doctype vml><VStack/>"#,
            #"<!doctype swiftui+vml><VStack><!ENTITY x "y"></VStack>"#,
            #"<VStack><!doctype swiftui+vml></VStack>"#,
            #"stray<!doctype swiftui+vml><VStack/>"#,
            #"<!doctype swiftui+vml>"#,
        ]

        for payload in rejectedPayloads {
            var cursor: FyreNodeID = 99
            do {
                _ = try LocalVMLParser.parse(payload, startingNodeID: &cursor)
                Issue.record("Expected disallowed DTD/doctype payload to fail: \(payload)")
            } catch let error as LocalVMLParseError {
                switch error {
                case .xmlParseError, .missingRootElement:
                    break
                default:
                    Issue.record("Unexpected error \(error) for payload: \(payload)")
                }
            }
            #expect(cursor == 99)
        }
    }

    // MARK: - LocalVMLSerializer

    @Test("LocalVMLSerializer escapes XML, sorts attributes deterministically, skips comments/doctypes, unwraps containers, and round-trips")
    func serializerRoundTripEscapingSortingAndFiltering() throws {
        let specialAttr = "a & b < c > d \"quoted\" 'single'"
        let specialText = "5 < 10 & 10 > 5 \"ok\" 'yes'"

        let fragment = FyreSubtreeNode(
            id: 10,
            kind: .documentFragment,
            children: [
                FyreSubtreeNode(id: 11, kind: .comment, textValue: "ignored fragment comment"),
                FyreSubtreeNode(
                    id: 12,
                    kind: .element,
                    tagName: "Text",
                    attributes: ["z": "last", "a": specialAttr, "m": "mid"],
                    children: [
                        FyreSubtreeNode(id: 13, kind: .text, textValue: specialText),
                    ]
                ),
            ]
        )

        let tree = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(id: 2, kind: .documentType, tagName: "swiftui+vml"),
                FyreSubtreeNode(id: 3, kind: .comment, textValue: "top comment"),
                FyreSubtreeNode(
                    id: 4,
                    kind: .element,
                    tagName: "VStack",
                    attributes: ["spacing": "12", "alignment": "leading"],
                    children: [
                        fragment,
                        FyreSubtreeNode(
                            id: 14,
                            kind: .element,
                            tagName: "Image",
                            attributes: ["systemName": "wifi.slash"],
                            children: [
                                FyreSubtreeNode(id: 15, kind: .comment, textValue: "only comment child"),
                            ]
                        ),
                        FyreSubtreeNode(
                            id: 16,
                            kind: .template,
                            tagName: "template",
                            attributes: ["rel": "disconnected", "presentation": "overlay"],
                            children: [
                                FyreSubtreeNode(
                                    id: 17,
                                    kind: .element,
                                    tagName: "Text",
                                    children: [
                                        FyreSubtreeNode(id: 18, kind: .text, textValue: "Offline"),
                                    ]
                                ),
                            ]
                        ),
                    ]
                ),
            ]
        )

        let serialized = LocalVMLSerializer.serialize(tree)
        let expected =
            #"<VStack alignment="leading" spacing="12">"#
            + #"<Text a="a &amp; b &lt; c &gt; d &quot;quoted&quot; &apos;single&apos;" m="mid" z="last">"#
            + #"5 &lt; 10 &amp; 10 &gt; 5 &quot;ok&quot; &apos;yes&apos;"#
            + #"</Text>"#
            + #"<Image systemName="wifi.slash"/>"#
            + #"<template presentation="overlay" rel="disconnected"><Text>Offline</Text></template>"#
            + #"</VStack>"#
        #expect(serialized == expected)

        // Round-trip through LocalVMLParser and re-serialize for canonical stability.
        var nextID: FyreNodeID = 1
        let reparsed = try LocalVMLParser.parse(serialized, startingNodeID: &nextID)
        let reserialized = LocalVMLSerializer.serialize(reparsed)
        #expect(reserialized == serialized)

        let reparsedVStack = try #require(reparsed.children.first)
        #expect(reparsedVStack.tagName == "VStack")
        #expect(reparsedVStack.children.count == 3)
        #expect(reparsedVStack.children[0].attributes["a"] == specialAttr)
        #expect(reparsedVStack.children[0].children.first?.textValue == specialText)
        #expect(reparsedVStack.children[1].tagName == "Image")
        #expect(reparsedVStack.children[1].children.isEmpty)
        #expect(reparsedVStack.children[2].kind == .template)
        #expect(reparsedVStack.children[2].attributes["rel"] == "disconnected")
    }

    @Test("LocalVMLSerializer handles 2,000-deep trees iteratively without stack overflow")
    func serializerDeepTreeIterativeSafety() {
        let depth = 2_000
        var node = FyreSubtreeNode(id: FyreNodeID(depth + 1), kind: .text, textValue: "Leaf & End")
        for level in stride(from: depth, through: 1, by: -1) {
            node = FyreSubtreeNode(
                id: FyreNodeID(level),
                kind: .element,
                tagName: "G",
                attributes: ["d": "\(level)"],
                children: [node]
            )
        }
        let doc = FyreSubtreeNode(id: 0, kind: .document, children: [node])

        let serialized = LocalVMLSerializer.serialize(doc)
        #expect(serialized.hasPrefix(#"<G d="1"><G d="2">"#))
        #expect(serialized.contains(#"<G d="2000">Leaf &amp; End</G>"#))
        #expect(serialized.hasSuffix("</G></G>"))
    }

    // MARK: - LocalVMLMockHost PWA Offline Cache, Failing Routes, Connection State & Reachability

    @Test("LocalVMLMockHost distinguishes PWA offline cache hits, offline cache misses, and HTTP 500 failing routes")
    func localHostOfflineCacheHitsMissesAndFailingRoutes() async throws {
        let host = LocalVMLMockHost()
        let delegate = RichBridgeDelegate()
        host.delegate = delegate

        let cachedURL = try #require(URL(string: "https://fyre.local/dashboard"))
        let dynamicCachedURL = try #require(URL(string: "https://fyre.local/sw-item?id=42"))
        let liveOnlyURL = try #require(URL(string: "https://fyre.local/live-only"))
        let serverErrorURL = try #require(URL(string: "https://fyre.local/server-500"))
        let explicitOfflineURL = try #require(URL(string: "https://fyre.local/explicit-offline"))

        host.registerRoute("/dashboard", vml: "<VStack><Text>Live Dashboard</Text></VStack>")
        host.registerOfflineCachedRoute("/dashboard", vml: "<VStack><Text>Cached Dashboard</Text></VStack>")
        host.registerDynamicOfflineCachedRoute("/sw-item") { url, acceptHeader, parsed in
            #expect(acceptHeader.contains(FyreMediaType.swiftUIVML))
            #expect(parsed.mediaType == FyreMediaType.swiftUIVML)
            let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value ?? "0"
            return "<VStack><Text>SW Cached Item \(id)</Text></VStack>"
        }
        host.registerRoute("/live-only", vml: "<VStack><Text>Online Only</Text></VStack>")
        host.registerFailingRoute("/server-500", statusCode: 500, message: "Internal Server Error", isOffline: false)
        host.registerFailingRoute("/explicit-offline", statusCode: nil, message: "Offline Route", isOffline: true)

        // 1. Online: /dashboard serves live route; /server-500 triggers statusCode 500; /explicit-offline triggers isOffline: true.
        let tabID = try await host.createTab(initialURL: cachedURL, geometry: GeometrySnapshot())
        #expect(host.currentRoot(for: tabID)?.children.first?.children.first?.children.first?.textValue == "Live Dashboard")

        await host.navigate(tabID: tabID, url: serverErrorURL)
        let http500 = try #require(delegate.failures.last)
        #expect(http500.0 == tabID)
        #expect(http500.1 == FyreNavigationFailure(
            url: serverErrorURL,
            message: "Internal Server Error",
            statusCode: 500,
            isOffline: false
        ))

        await host.navigate(tabID: tabID, url: explicitOfflineURL)
        let explicitOffline = try #require(delegate.failures.last)
        #expect(explicitOffline.1 == FyreNavigationFailure(
            url: explicitOfflineURL,
            message: "Offline Route",
            statusCode: nil,
            isOffline: true
        ))

        // Online fallback to offline-cached-only route succeeds.
        await host.navigate(tabID: tabID, url: dynamicCachedURL)
        #expect(host.currentRoot(for: tabID)?.children.first?.children.first?.children.first?.textValue == "SW Cached Item 42")

        // 2. Simulated offline: SW offline-cached routes succeed (200 OK commit + navigation), uncached routes fail with isOffline: true!
        host.setSimulatedOffline(true)
        #expect(host.isSimulatedOffline == true)

        let commitsBeforeCached = delegate.commits.count
        let navsBeforeCached = delegate.navigations.count
        await host.navigate(tabID: tabID, url: cachedURL)
        #expect(delegate.commits.count == commitsBeforeCached + 1)
        #expect(delegate.navigations.count == navsBeforeCached + 1)
        #expect(host.currentRoot(for: tabID)?.children.first?.children.first?.children.first?.textValue == "Cached Dashboard")

        // Dynamic offline-cached route succeeds while offline.
        await host.navigate(tabID: tabID, url: dynamicCachedURL)
        #expect(host.currentRoot(for: tabID)?.children.first?.children.first?.children.first?.textValue == "SW Cached Item 42")

        // Uncached route while offline emits offline navigation failure.
        let failuresBeforeMiss = delegate.failures.count
        await host.navigate(tabID: tabID, url: liveOnlyURL)
        #expect(delegate.failures.count == failuresBeforeMiss + 1)
        #expect(delegate.failures.last?.1 == FyreNavigationFailure(
            url: liveOnlyURL,
            message: "The Internet connection appears to be offline.",
            statusCode: nil,
            isOffline: true
        ))

        // createTab(initialURL:) while offline also checks offline cache vs offline failure.
        let offlineTabOK = try await host.createTab(initialURL: cachedURL, geometry: GeometrySnapshot())
        #expect(host.currentRoot(for: offlineTabOK)?.children.first?.children.first?.children.first?.textValue == "Cached Dashboard")

        let failuresBeforeCreateMiss = delegate.failures.count
        let offlineTabMiss = try await host.createTab(initialURL: liveOnlyURL, geometry: GeometrySnapshot())
        #expect(host.currentRoot(for: offlineTabMiss) == nil)
        #expect(delegate.failures.count == failuresBeforeCreateMiss + 1)
        #expect(delegate.failures.last?.0 == offlineTabMiss)
        #expect(delegate.failures.last?.1.isOffline == true)

        // loadVML while offline: hits offline cache when registered, emits offline failure on cache miss.
        let loadHit = host.loadVML("<VStack><Text>Ignored Raw</Text></VStack>", into: offlineTabMiss, url: cachedURL)
        #expect(loadHit != nil)
        #expect(host.currentRoot(for: offlineTabMiss)?.children.first?.children.first?.children.first?.textValue == "Cached Dashboard")

        let failuresBeforeLoadMiss = delegate.failures.count
        let loadMiss = host.loadVML("<VStack><Text>Direct</Text></VStack>", into: offlineTabMiss, url: liveOnlyURL)
        #expect(loadMiss == nil)
        #expect(delegate.failures.count == failuresBeforeLoadMiss + 1)
        #expect(delegate.failures.last?.1 == FyreNavigationFailure(
            url: liveOnlyURL,
            message: "The Internet connection appears to be offline.",
            statusCode: nil,
            isOffline: true
        ))

        // Back online: previously failing route recovers after re-registering healthy route.
        host.setSimulatedOffline(false)
        #expect(host.isSimulatedOffline == false)
        host.registerRoute("/server-500", vml: "<VStack><Text>Recovered</Text></VStack>")
        await host.navigate(tabID: tabID, url: serverErrorURL)
        #expect(host.currentRoot(for: tabID)?.children.first?.children.first?.children.first?.textValue == "Recovered")
    }

    @Test("LocalVMLMockHost simulates connection states via FIFO queue, records reachability, and preserves legacy delegate fallback")
    func localHostConnectionStateReachabilityAndLegacyDelegateFallback() async throws {
        let host = LocalVMLMockHost()
        let richDelegate = RichBridgeDelegate()
        host.delegate = richDelegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let url = try #require(URL(string: "https://fyre.local/live"))

        host.simulateConnectionState(tabID: tabID, state: .launch)
        host.simulateConnectionState(tabID: tabID, state: .connecting)
        _ = host.loadVML("<VStack><Text>Ready</Text></VStack>", into: tabID, url: url)
        host.simulateConnectionState(tabID: tabID, state: .connected)
        host.simulateConnectionState(tabID: tabID, state: .disconnected(reason: "Network dropped"))

        #expect(richDelegate.timeline == [
            .connectionState(tabID, .launch),
            .connectionState(tabID, .connecting),
            .commit(1),
            .navigation(url),
            .connectionState(tabID, .connected),
            .connectionState(tabID, .disconnected(reason: "Network dropped")),
        ])

        // Reachability updates are recorded and do not overwrite simulated offline mode.
        host.setSimulatedOffline(true)
        let r1 = FyreReachabilityState(isConnected: true, isExpensive: false, isConstrained: false, interfaceKind: "wifi")
        let r2 = FyreReachabilityState(isConnected: false, isExpensive: true, isConstrained: true, interfaceKind: "cellular")
        await host.setNetworkReachability(r1)
        await host.setNetworkReachability(r2)
        #expect(host.recordedReachabilityStates == [r1, r2])
        #expect(host.isSimulatedOffline == true)

        // Legacy delegate (only implementing old hostDidFailNavigation) still receives failures via default extension.
        let legacyDelegate = LegacyOnlyDelegate()
        host.delegate = legacyDelegate
        let missingURL = try #require(URL(string: "https://fyre.local/uncached"))
        await host.navigate(tabID: tabID, url: missingURL)
        #expect(legacyDelegate.failures == [
            .init(
                tabID: tabID,
                url: missingURL,
                errorDescription: "The Internet connection appears to be offline."
            )
        ])

        // Closed tab & shutdown guards ignore connection state simulations and reachability writes.
        await host.closeTab(tabID)
        host.delegate = richDelegate
        let countBeforeClosed = richDelegate.connectionStates.count
        host.simulateConnectionState(tabID: tabID, state: .connected)
        #expect(richDelegate.connectionStates.count == countBeforeClosed)

        await host.shutdown()
        await host.setNetworkReachability(FyreReachabilityState(isConnected: true))
        #expect(host.recordedReachabilityStates == [r1, r2])
    }

    // MARK: - ProgrammaticMockHost Reachability, Connection State & Rich Navigation Failures

    @Test("ProgrammaticMockHost records reachability, emits connection states & rich failures via FIFO, and resets recordings")
    func programmaticHostReachabilityConnectionStatesAndRichFailures() async throws {
        let host = ProgrammaticMockHost()
        let richDelegate = RichBridgeDelegate()
        host.delegate = richDelegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let url = try #require(URL(string: "https://example.com/app"))

        let wifi = FyreReachabilityState(isConnected: true, isExpensive: false, isConstrained: false, interfaceKind: "wifi")
        let offline = FyreReachabilityState(isConnected: false, isExpensive: false, isConstrained: false, interfaceKind: "none")
        await host.setNetworkReachability(wifi)
        await host.setNetworkReachability(offline)
        #expect(host.recordedReachabilityStates == [wifi, offline])

        let richFailure = FyreNavigationFailure(url: url, message: "Bad Gateway", statusCode: 502, isOffline: false)
        host.emitConnectionState(tabID: tabID, state: .connecting)
        host.emitNavigationFailure(tabID: tabID, failure: richFailure)
        host.emitConnectionState(tabID: tabID, state: .error(richFailure))

        #expect(richDelegate.timeline == [
            .connectionState(tabID, .connecting),
            .failure(tabID, richFailure),
            .connectionState(tabID, .error(richFailure)),
        ])

        // Legacy emitNavigationFailure(tabID:url:errorDescription:) continues to work for both rich and legacy delegates.
        host.emitNavigationFailure(tabID: tabID, url: url, errorDescription: "Legacy error")
        #expect(richDelegate.failures.last?.1 == FyreNavigationFailure(
            url: url,
            message: "Legacy error",
            statusCode: nil,
            isOffline: false
        ))

        let legacyDelegate = LegacyOnlyDelegate()
        host.delegate = legacyDelegate
        host.emitNavigationFailure(tabID: tabID, failure: richFailure)
        host.emitNavigationFailure(tabID: tabID, url: url, errorDescription: "Plain failure")
        #expect(legacyDelegate.failures == [
            .init(tabID: tabID, url: url, errorDescription: "Bad Gateway"),
            .init(tabID: tabID, url: url, errorDescription: "Plain failure"),
        ])

        // resetRecordings clears recordedReachabilityStates.
        host.resetRecordings()
        #expect(host.recordedReachabilityStates.isEmpty)

        // Closed tab and post-shutdown guards suppress emissions and recordings.
        host.delegate = richDelegate
        let statesBeforeClose = richDelegate.connectionStates.count
        let failuresBeforeClose = richDelegate.failures.count
        await host.closeTab(tabID)
        host.emitConnectionState(tabID: tabID, state: .disconnected(reason: "Closed"))
        host.emitNavigationFailure(tabID: tabID, failure: richFailure)
        #expect(richDelegate.connectionStates.count == statesBeforeClose)
        #expect(richDelegate.failures.count == failuresBeforeClose)

        await host.shutdown()
        await host.setNetworkReachability(wifi)
        #expect(host.recordedReachabilityStates.isEmpty)
    }
}
