import Foundation
import SwiftUI
import Synchronization
import Testing
#if os(macOS)
import AppKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

/// Deterministic test double for ``FyreReachabilityProviding`` so tests never depend on live network changes.
private final class MockReachabilityProvider: FyreReachabilityProviding, Sendable {
    private struct State: Sendable {
        var onUpdate: (@Sendable (FyreReachabilitySnapshot) -> Void)?
        var startCount: Int = 0
        var stopCount: Int = 0
        var isRunning: Bool = false
    }

    private let state = Mutex(State())

    var startCount: Int {
        state.withLock { $0.startCount }
    }

    var stopCount: Int {
        state.withLock { $0.stopCount }
    }

    var isRunning: Bool {
        state.withLock { $0.isRunning }
    }

    func start(onUpdate: @escaping @Sendable (FyreReachabilitySnapshot) -> Void) {
        state.withLock { state in
            state.startCount += 1
            state.isRunning = true
            state.onUpdate = onUpdate
        }
    }

    func stop() {
        state.withLock { state in
            state.stopCount += 1
            state.isRunning = false
            state.onUpdate = nil
        }
    }

    func emit(_ snapshot: FyreReachabilitySnapshot) {
        let callback = state.withLock { $0.onUpdate }
        callback?(snapshot)
    }
}

@Suite("App Lifecycle, Deep Links, Multi-Window, State Restoration & Offline UX", .serialized)
struct AppLifecycleAndOfflineTests {
    @MainActor
    private static func spinMainRunLoop(_ seconds: TimeInterval = 0.015) {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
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
                spinMainRunLoop(0.01)
                try? await Task.sleep(for: .milliseconds(10))
                if condition() { return true }
            }
        }
        return condition()
    }

    // MARK: - 1. Deep Links & Universal Links

    @Test("FyreDeepLinkConfiguration.resolve validates schemes, host allowlists, custom scheme rewriting, path traversal, and transforms")
    func deepLinkConfigurationResolve() throws {
        let shopOrigin = try #require(URL(string: "https://shop.example.com"))
        let defaultConfig = FyreDeepLinkConfiguration()

        // Default allows https and http with valid hosts.
        let httpsURL = try #require(URL(string: "https://example.com/items/7?sort=asc#top"))
        let httpURL = try #require(URL(string: "http://example.com/health"))
        #expect(defaultConfig.resolve(httpsURL) == httpsURL)
        #expect(defaultConfig.resolve(httpURL) == httpURL)

        // Dangerous and disallowed schemes are rejected.
        #expect(defaultConfig.resolve(try #require(URL(string: "javascript:alert(1)"))) == nil)
        #expect(defaultConfig.resolve(try #require(URL(string: "file:///etc/passwd"))) == nil)
        #expect(defaultConfig.resolve(try #require(URL(string: "data:text/html,<script>alert(1)</script>"))) == nil)
        #expect(defaultConfig.resolve(try #require(URL(string: "vbscript:msgbox(1)"))) == nil)
        #expect(defaultConfig.resolve(try #require(URL(string: "https:///missing-host"))) == nil)

        // Custom scheme rewriting preserves path, query, and fragment safely.
        let rewriteConfig = FyreDeepLinkConfiguration(
            allowedHosts: ["shop.example.com"],
            customSchemeToOrigin: ["fyreapp": shopOrigin]
        )
        let customDeepLink = try #require(URL(string: "fyreapp://products/42?tab=specs"))
        #expect(
            rewriteConfig.resolve(customDeepLink)?.absoluteString
                == "https://shop.example.com/products/42?tab=specs"
        )

        let uppercaseCustom = try #require(URL(string: "FYREAPP://products/42?tab=specs#reviews"))
        #expect(
            rewriteConfig.resolve(uppercaseCustom)?.absoluteString
                == "https://shop.example.com/products/42?tab=specs#reviews"
        )

        let tripleSlashCustom = try #require(URL(string: "fyreapp:///orders/99"))
        #expect(
            rewriteConfig.resolve(tripleSlashCustom)?.absoluteString
                == "https://shop.example.com/orders/99"
        )

        // Origin with base path appends safely.
        let basePathOrigin = try #require(URL(string: "https://shop.example.com/store"))
        let basePathConfig = FyreDeepLinkConfiguration(
            customSchemeToOrigin: ["fyreapp": basePathOrigin]
        )
        #expect(
            basePathConfig.resolve(try #require(URL(string: "fyreapp://orders/42")))?.absoluteString
                == "https://shop.example.com/store/orders/42"
        )

        // Path traversal, encoded traversal, backslash, null byte, userinfo, and port injection are rejected.
        let traversalCandidates = [
            "fyreapp://../etc/passwd",
            "fyreapp://products/../../secret",
            "fyreapp://products/%2e%2e/secret",
            "fyreapp://products/%2E%2E/secret",
            "fyreapp://products/%252e%252e/secret",
            "fyreapp://products/foo%5cbar",
            "fyreapp://products/foo%00bar",
            "fyreapp://user:pass@products/42",
            "fyreapp://products:8080/42",
        ]
        for raw in traversalCandidates {
            if let url = URL(string: raw) {
                #expect(rewriteConfig.resolve(url) == nil, "Expected traversal candidate to be rejected: \(raw)")
            }
        }

        // Host allowlist filters direct Universal Links (case-insensitive).
        #expect(
            rewriteConfig.resolve(try #require(URL(string: "https://SHOP.EXAMPLE.COM/cart")))?.absoluteString
                == "https://SHOP.EXAMPLE.COM/cart"
        )
        #expect(
            rewriteConfig.resolve(try #require(URL(string: "https://evil.example.com/cart"))) == nil
        )

        // Custom transform rewrites or rejects, and cannot produce an unsafe scheme.
        let transformConfig = FyreDeepLinkConfiguration(
            allowedSchemes: ["https"],
            transform: { url in
                if url.path.hasPrefix("/blocked") {
                    return nil
                }
                if url.path == "/unsafe" {
                    return URL(string: "javascript:alert(1)")
                }
                var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let existingItems = comps?.queryItems ?? []
                comps?.queryItems = existingItems + [URLQueryItem(name: "src", value: "deeplink")]
                return comps?.url
            }
        )
        #expect(
            transformConfig.resolve(try #require(URL(string: "https://example.com/home")))?.absoluteString
                == "https://example.com/home?src=deeplink"
        )
        #expect(transformConfig.resolve(try #require(URL(string: "https://example.com/blocked"))) == nil)
        #expect(transformConfig.resolve(try #require(URL(string: "https://example.com/unsafe"))) == nil)
        #expect(transformConfig.resolve(try #require(URL(string: "http://example.com/home"))) == nil)

        // Equatable semantics.
        #expect(
            FyreDeepLinkConfiguration(allowedHosts: ["Example.COM"])
                == FyreDeepLinkConfiguration(allowedHosts: ["example.com"])
        )
        #expect(transformConfig == transformConfig)
    }

    @Test("fyreHandleDeepLinks and FyreDeepLinkRouter navigate a live FyreTabSession and drop rejected URLs")
    @MainActor
    func deepLinksNavigateLiveSession() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)
        let session = try await engine.openTab()
        defer {
            Task { @MainActor in
                await engine.shutdown()
            }
        }

        let shopOrigin = try #require(URL(string: "https://shop.example.com"))
        let config = FyreDeepLinkConfiguration(
            allowedHosts: ["shop.example.com"],
            customSchemeToOrigin: ["fyreapp": shopOrigin]
        )

        // Verify the ViewModifier wrapper compiles cleanly on SwiftUI View.
        let _ = FyreView(session: session)
            .fyreHandleDeepLinks(session: session, configuration: config)
        let _ = FyreView(session: session, deepLinkConfiguration: config)

        // Drive the exact modifier handler backing `.fyreHandleDeepLinks(session:configuration:)`.
        let modifier = FyreDeepLinkModifier(session: session, configuration: config)

        let rejectedJS = try #require(URL(string: "javascript:alert(1)"))
        let rejectedHost = try #require(URL(string: "https://evil.example.com/orders"))
        #expect(modifier.handleIncomingURL(rejectedJS) == nil)
        #expect(modifier.handleIncomingURL(rejectedHost) == nil)

        let incomingCustom = try #require(URL(string: "fyreapp://products/42?tab=specs"))
        let expectedResolved = try #require(URL(string: "https://shop.example.com/products/42?tab=specs"))
        let resolved = modifier.handleIncomingURL(incomingCustom)
        #expect(resolved == expectedResolved)

        let router = FyreDeepLinkRouter(configuration: config)
        let universalLink = try #require(URL(string: "https://shop.example.com/checkout"))
        #expect(router.handle(universalLink, session: session) == universalLink)

        let navigated = await Self.waitUntil {
            host.recordedNavigations.count == 2
        }
        #expect(navigated == true)
        #expect(
            host.recordedNavigations == [
                ProgrammaticMockHost.RecordedNavigation(tabID: session.id, action: .navigate(url: expectedResolved)),
                ProgrammaticMockHost.RecordedNavigation(tabID: session.id, action: .navigate(url: universalLink)),
            ]
        )

        await engine.shutdown()
    }

    // MARK: - 2. Multi-Window `window.open` Scene Support

    @Test("FyreWindowCoordinator binds to session.navigation.onWindowOpen and dispatches FyreWindowOpenRequest")
    @MainActor
    func windowCoordinatorDispatchesWindowOpenRequests() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)
        let session = try await engine.openTab()

        let coordinator = FyreWindowCoordinator()
        var receivedRequests: [FyreWindowOpenRequest] = []
        coordinator.onOpenRequest = { request in
            receivedRequests.append(request)
        }

        coordinator.bind(to: session)

        let popupURL = try #require(URL(string: "https://docs.example.com/reference?section=api"))
        session.navigation.onWindowOpen?(popupURL)

        let latest = try #require(coordinator.latestRequest)
        #expect(latest.url == popupURL)
        #expect(coordinator.dispatchRevision == 1)
        #expect(coordinator.pendingRequests == [latest])
        #expect(coordinator.requestHistory == [latest])
        #expect(receivedRequests == [latest])

        // Codable + Hashable round-trip for SwiftUI WindowGroup(id:for:) payloads.
        let richRequest = FyreWindowOpenRequest(
            url: popupURL,
            targetName: "docs-window",
            features: "width=900,height=640"
        )
        let encoded = try JSONEncoder().encode(richRequest)
        let decoded = try JSONDecoder().decode(FyreWindowOpenRequest.self, from: encoded)
        #expect(decoded == richRequest)

        // Unsafe URLs are rejected without incrementing dispatchRevision.
        let unsafeURL = try #require(URL(string: "javascript:window.close()"))
        session.navigation.onWindowOpen?(unsafeURL)
        #expect(coordinator.dispatchRevision == 1)
        #expect(coordinator.pendingRequests.count == 1)

        // Consuming pending requests drains pending queue while retaining history.
        let drained = coordinator.consumeAllPendingRequests()
        #expect(drained == [latest])
        #expect(coordinator.pendingRequests.isEmpty)
        #expect(coordinator.requestHistory == [latest])

        // Unbinding clears the navigation hook.
        coordinator.unbind(from: session)
        #expect(session.navigation.onWindowOpen == nil)

        // Verify ViewModifier compiles cleanly across platforms.
        let _ = FyreView(session: session)
            .fyreWindowOpenSupport(session: session, windowID: "fyre-secondary", coordinator: coordinator)

        await engine.shutdown()
    }

    // MARK: - 3. State Restoration

    @Test("FyreRestorableSessionState supports Codable round-trip and rejects corrupt or >64 KB payloads")
    func restorableSessionStateRoundTripAndValidation() throws {
        let url = try #require(URL(string: "https://app.example.com/orders/42?view=detail"))
        let timestamp = Date(timeIntervalSinceReferenceDate: 790_123_456.789123)
        let original = FyreRestorableSessionState(
            currentURL: url,
            title: "Order #42",
            scrollOffsets: [
                "id:main-scroll": FyreSavedScrollOffset(x: 0, y: 420.5),
                "id:gallery": FyreSavedScrollOffset(x: 128.25, y: 0),
            ],
            timestamp: timestamp
        )

        let data = try #require(original.encodedData())
        #expect(data.count <= FyreRestorableSessionState.maxEncodedByteCount)

        let decoded = try #require(FyreRestorableSessionState.decode(from: data))
        #expect(decoded == original)

        // Reject empty and corrupt JSON payloads.
        #expect(FyreRestorableSessionState.decode(from: Data()) == nil)
        #expect(FyreRestorableSessionState.decode(from: Data("{not valid json".utf8)) == nil)
        #expect(FyreRestorableSessionState.decode(from: Data("{\"schemaVersion\":99,\"currentURL\":\"https://example.com\",\"timestamp\":0}".utf8)) == nil)

        // Reject unsafe URL schemes on both encode and decode.
        let unsafeState = FyreRestorableSessionState(
            currentURL: try #require(URL(string: "javascript:alert(1)")),
            title: "XSS"
        )
        #expect(unsafeState.encodedData() == nil)
        let unsafeJSON = Data("{\"schemaVersion\":1,\"currentURL\":\"file:///etc/passwd\",\"timestamp\":0}".utf8)
        #expect(FyreRestorableSessionState.decode(from: unsafeJSON) == nil)

        // Reject oversized (>64 KB) payloads on both encode and decode.
        let hugeTitle = String(repeating: "A", count: FyreRestorableSessionState.maxEncodedByteCount + 1_024)
        let oversizedState = FyreRestorableSessionState(currentURL: url, title: hugeTitle)
        #expect(oversizedState.encodedData() == nil)
        do {
            _ = try oversizedState.encodedDataStrict()
            Issue.record("Expected encodedDataStrict() to throw payloadTooLarge")
        } catch let error as FyreStateRestorationError {
            if case let .payloadTooLarge(byteCount, limit) = error {
                #expect(byteCount > limit)
                #expect(limit == FyreRestorableSessionState.maxEncodedByteCount)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        let oversizedRawData = Data(repeating: 0x20, count: FyreRestorableSessionState.maxEncodedByteCount + 1)
        #expect(FyreRestorableSessionState.decode(from: oversizedRawData) == nil)
        do {
            _ = try FyreRestorableSessionState.decodeStrict(from: oversizedRawData)
            Issue.record("Expected decodeStrict(from:) to throw payloadTooLarge")
        } catch let error as FyreStateRestorationError {
            if case let .payloadTooLarge(byteCount, limit) = error {
                #expect(byteCount == FyreRestorableSessionState.maxEncodedByteCount + 1)
                #expect(limit == FyreRestorableSessionState.maxEncodedByteCount)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
    }

    @Test("State restoration persists active URL/scroll offsets and restores on relaunch without clobbering explicit overrides")
    @MainActor
    func stateRestorationRelaunchBehavior() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)

        // Session 1: navigate to /orders/42 with scrolled ScrollView, then capture encoded state.
        let session1 = try await engine.openTab()
        let homeURL = try #require(URL(string: "https://app.example.com/home"))
        let ordersURL = try #require(URL(string: "https://app.example.com/orders/42"))
        let overrideURL = try #require(URL(string: "https://app.example.com/promo"))

        let doc = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "ScrollView",
                    attributes: ["id": "orders-list"]
                ),
            ]
        )
        host.emitOps(tabID: session1.id, ops: [.resetDocument(root: doc)])
        host.emitNavigation(
            FyreNavigationEvent(
                tabID: session1.id,
                kind: .committed,
                url: ordersURL,
                title: "Order 42",
                entryIndex: 1,
                entryKey: "orders-42"
            )
        )
        #expect(await Self.waitUntil { session1.navigation.rootEntry?.url == ordersURL && session1.store.node(for: 2) != nil } == true)

        session1.geometry.updateScroll(
            2,
            metrics: FyreScrollMetrics(
                offsetX: 0,
                offsetY: 315,
                contentWidth: 320,
                contentHeight: 1600,
                viewportWidth: 320,
                viewportHeight: 600
            )
        )

        let restorer1 = FyreSessionStateRestorer()
        let persistedData = try #require(restorer1.captureEncodedData(from: session1))
        let decoded = try #require(FyreRestorableSessionState.decode(from: persistedData))
        #expect(decoded.currentURL == ordersURL)
        #expect(decoded.title == "Order 42")
        #expect(decoded.scrollOffsets["id:orders-list"] == FyreSavedScrollOffset(x: 0, y: 315))

        // Session 2 (relaunch with defaultURL == homeURL): restores persisted /orders/42 and scroll offset.
        let session2 = try await engine.openTab()
        host.emitNavigation(
            FyreNavigationEvent(
                tabID: session2.id,
                kind: .committed,
                url: homeURL,
                title: "Home",
                entryIndex: 0,
                entryKey: "home"
            )
        )
        #expect(await Self.waitUntil { session2.navigation.rootEntry?.url == homeURL } == true)

        host.resetRecordings()
        let restorer2 = FyreSessionStateRestorer()
        let restored = restorer2.restoreIfNeeded(
            into: session2,
            from: persistedData,
            defaultURL: homeURL,
            explicitOverrideURL: nil
        )
        #expect(restored?.currentURL == ordersURL)
        #expect(
            await Self.waitUntil {
                host.recordedNavigations.contains(
                    ProgrammaticMockHost.RecordedNavigation(tabID: session2.id, action: .navigate(url: ordersURL))
                )
            } == true
        )

        // When target document mounts, pending scroll offsets replay via session.scrollTo.
        host.emitOps(tabID: session2.id, ops: [.resetDocument(root: doc)])
        #expect(await Self.waitUntil { session2.store.node(for: 2) != nil } == true)
        restorer2.applyPendingScrollOffsetsIfPossible(to: session2)
        #expect(session2.latestScrollCommand?.target == .offset(containerNodeID: 2, x: 0, y: 315))

        // Session 3 (relaunch with explicitOverrideURL): must NOT restore persisted URL.
        let session3 = try await engine.openTab()
        host.resetRecordings()
        let restorer3 = FyreSessionStateRestorer()
        let skippedRestore = restorer3.restoreIfNeeded(
            into: session3,
            from: persistedData,
            defaultURL: homeURL,
            explicitOverrideURL: overrideURL
        )
        #expect(skippedRestore == nil)
        try? await Task.sleep(for: .milliseconds(15))
        #expect(host.recordedNavigations.isEmpty)

        // NSUserActivity continuation restores valid URLs and rejects unsafe ones.
        let activity = NSUserActivity(activityType: "dev.fyre.test.browse")
        activity.addUserInfoEntries(from: [FyreRestorableSessionState.userActivityStateKey: persistedData])
        let continuedURL = restorer3.continueUserActivity(activity, into: session3)
        #expect(continuedURL == ordersURL)
        #expect(
            await Self.waitUntil {
                host.recordedNavigations.contains(
                    ProgrammaticMockHost.RecordedNavigation(tabID: session3.id, action: .navigate(url: ordersURL))
                )
            } == true
        )

        // Verify ViewModifier compiles cleanly across all platforms.
        let _ = FyreView(session: session2)
            .fyreStateRestoration(
                session: session2,
                storageKey: "fyre.test.restoration",
                defaultURL: homeURL,
                activityType: "dev.fyre.test.browse"
            )

        await engine.shutdown()
    }

    // MARK: - 4. Network Reachability Monitor & Offline / Reconnect UX

    @Test("FyreReachabilityMonitor starts lazily, stops on stop()/deinit, tracks interfaces, and fires onReconnect ONLY on false -> true")
    @MainActor
    func reachabilityMonitorTransitionsAndLifecycle() async throws {
        let provider = MockReachabilityProvider()
        var reconnectCount = 0

        do {
            let monitor = FyreReachabilityMonitor(provider: provider)
            #expect(provider.startCount == 0)
            #expect(monitor.isMonitoring == false)
            #expect(monitor.isConnected == true)
            #expect(monitor.isExpensive == false)
            #expect(monitor.isConstrained == false)

            monitor.onReconnect = {
                reconnectCount += 1
            }

            // Start is idempotent.
            monitor.start()
            monitor.start()
            #expect(provider.startCount == 1)
            #expect(monitor.isMonitoring == true)

            // Online -> online interface switch must NOT fire onReconnect.
            provider.emit(.connected(interfaceKind: .cellular, isExpensive: true, isConstrained: true))
            #expect(await Self.waitUntil { monitor.interfaceKind == .cellular } == true)
            #expect(monitor.isConnected == true)
            #expect(monitor.isExpensive == true)
            #expect(monitor.isConstrained == true)
            #expect(reconnectCount == 0)
            #expect(monitor.reconnectRevision == 0)

            // Online -> offline must NOT fire onReconnect.
            provider.emit(.offline)
            #expect(await Self.waitUntil { monitor.isConnected == false } == true)
            #expect(monitor.interfaceKind == .none)
            #expect(monitor.isExpensive == false)
            #expect(monitor.isConstrained == false)
            #expect(reconnectCount == 0)

            // Offline -> offline duplicate must NOT fire onReconnect.
            provider.emit(.offline)
            try? await Task.sleep(for: .milliseconds(15))
            #expect(reconnectCount == 0)

            // Offline -> online MUST fire onReconnect and increment reconnectRevision.
            provider.emit(.connected(interfaceKind: .wiredEthernet))
            #expect(await Self.waitUntil { monitor.isConnected == true && reconnectCount == 1 } == true)
            #expect(monitor.interfaceKind == .wiredEthernet)
            #expect(monitor.reconnectRevision == 1)

            // Manual statusOverride supports deterministic offline -> online transition too.
            monitor.statusOverride = .offline
            #expect(monitor.isConnected == false)
            #expect(reconnectCount == 1)
            monitor.statusOverride = .connected(interfaceKind: .wifi)
            #expect(monitor.isConnected == true)
            #expect(monitor.interfaceKind == .wifi)
            #expect(reconnectCount == 2)
            monitor.statusOverride = nil

            // Explicit stop stops provider and ignores subsequent updates.
            monitor.stop()
            #expect(monitor.isMonitoring == false)
            #expect(provider.stopCount == 1)
            provider.emit(.offline)
            try? await Task.sleep(for: .milliseconds(15))
            #expect(monitor.isConnected == true)

            // Restart and let deinit stop deterministically.
            monitor.start()
            #expect(provider.startCount == 2)
            #expect(provider.isRunning == true)
        }

        // deinit stopped the provider deterministically.
        #expect(provider.stopCount == 2)
        #expect(provider.isRunning == false)
    }

    @Test("FyreOfflineBannerView manual retry and auto-retry on offline -> online transition")
    @MainActor
    func offlineBannerManualRetryAndReconnectPolicy() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)
        let session = try await engine.openTab()
        let provider = MockReachabilityProvider()
        let monitor = FyreReachabilityMonitor(provider: provider, initialSnapshot: .offline)

        let failedURL = try #require(URL(string: "https://app.example.com/dashboard"))
        host.emitNavigationFailure(
            tabID: session.id,
            url: failedURL,
            errorDescription: "The Internet connection appears to be offline."
        )
        #expect(await Self.waitUntil { session.lastFailedNavigationURL == failedURL } == true)

        // Manual retry button retries `lastFailedNavigationURL`.
        let banner = FyreOfflineBannerView(session: session, reachability: monitor)
        banner.triggerManualRetry()
        #expect(
            await Self.waitUntil {
                host.recordedNavigations == [
                    ProgrammaticMockHost.RecordedNavigation(tabID: session.id, action: .navigate(url: failedURL)),
                ]
            } == true
        )

        // When no failed navigation URL is stored, manual retry falls back to `session.reload()`.
        session.clearNavigationError()
        host.resetRecordings()
        banner.triggerManualRetry()
        #expect(
            await Self.waitUntil {
                host.recordedNavigations == [
                    ProgrammaticMockHost.RecordedNavigation(tabID: session.id, action: .reload),
                ]
            } == true
        )

        // With `autoReloadOnReconnect == false` and no active navigation error, reconnect does not reload.
        host.resetRecordings()
        let didReloadHealthy = FyreReconnectPolicy.handleReconnect(
            session: session,
            autoReloadOnReconnect: false
        )
        #expect(didReloadHealthy == false)
        try? await Task.sleep(for: .milliseconds(15))
        #expect(host.recordedNavigations.isEmpty)

        // With `autoReloadOnReconnect == false` AND an active failed navigation, reconnect STILL retries.
        host.emitNavigationFailure(tabID: session.id, url: failedURL, errorDescription: "Network lost")
        #expect(await Self.waitUntil { session.lastFailedNavigationURL == failedURL } == true)
        let didRetryFailed = FyreReconnectPolicy.handleReconnect(
            session: session,
            autoReloadOnReconnect: false
        )
        #expect(didRetryFailed == true)
        #expect(
            await Self.waitUntil {
                host.recordedNavigations == [
                    ProgrammaticMockHost.RecordedNavigation(tabID: session.id, action: .navigate(url: failedURL)),
                ]
            } == true
        )

        await engine.shutdown()
    }

    #if os(macOS)
    @Test("Mounted FyreView with FyreReachabilityMonitor auto-retries lastFailedNavigationURL on offline -> online transition")
    @MainActor
    func mountedFyreViewAutoRetriesOnReconnect() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host)
            let session = try await engine.openTab()
            let provider = MockReachabilityProvider()
            let monitor = FyreReachabilityMonitor(provider: provider)

            let doc = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [
                    FyreSubtreeNode(
                        id: 2,
                        kind: .element,
                        tagName: "Text",
                        children: [FyreSubtreeNode(id: 3, kind: .text, textValue: "Dashboard")]
                    ),
                ]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
            #expect(await Self.waitUntil { session.store.root != nil } == true)

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            // Inject reachability via environment modifier to verify environment wiring too.
            let rootView = FyreView(session: session)
                .fyreReachabilityMonitor(monitor)
                .frame(width: 420, height: 280)

            let hosting = NSHostingView(rootView: rootView)
            hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 280)
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 420, height: 280),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            defer {
                window.contentView = nil
                window.orderOut(nil)
            }

            // Mounting FyreView starts the reachability monitor lazily.
            #expect(await Self.waitUntil { monitor.isMonitoring && provider.startCount == 1 } == true)

            // Transition offline and simulate a failed navigation.
            provider.emit(.offline)
            #expect(await Self.waitUntil { monitor.isConnected == false } == true)
            Self.spinMainRunLoop(0.02)
            hosting.layoutSubtreeIfNeeded()

            let failedURL = try #require(URL(string: "https://app.example.com/reports/q4"))
            host.emitNavigationFailure(
                tabID: session.id,
                url: failedURL,
                errorDescription: "Offline"
            )
            #expect(await Self.waitUntil { session.lastFailedNavigationURL == failedURL } == true)
            host.resetRecordings()

            // Transition offline -> online: mounted FyreView automatically retries `failedURL`!
            provider.emit(.connected(interfaceKind: .wifi))
            let autoRetried = await Self.waitUntil {
                host.recordedNavigations.contains(
                    ProgrammaticMockHost.RecordedNavigation(tabID: session.id, action: .navigate(url: failedURL))
                )
            }
            #expect(autoRetried == true)
            #expect(monitor.isConnected == true)
            #expect(monitor.reconnectRevision == 1)

            await engine.shutdown()
        }
    }
    #endif
}
