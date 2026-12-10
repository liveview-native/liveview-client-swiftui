import Foundation
import SwiftUI
import Testing
#if os(macOS)
import AppKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

@Suite("Phase 3 Scroll Backchannel & Programmatic Scroll (#1588)", .serialized)
struct ScrollBackchannelTests {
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

    @Test("RenderOp.scrollTo and scrollIntoView clamp negatives, ignore non-finite values, and clear on resetDocument")
    @MainActor
    func scrollCommandsValidateAndReset() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)
        let session = try await engine.openTab()

        let doc = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "ScrollView",
                    children: [
                        FyreSubtreeNode(id: 3, kind: .element, tagName: "Text", attributes: ["id": "item-1"])
                    ]
                ),
            ]
        )
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
        #expect(await Self.waitUntil { session.store.node(for: 2) != nil } == true)

        // Negative offsets clamp to 0; non-finite offsets are ignored.
        host.emitOps(tabID: session.id, ops: [.scrollTo(nodeID: 2, x: -25, y: 180, animated: true)])
        #expect(await Self.waitUntil { session.latestScrollCommand != nil } == true)
        let firstCmd = try #require(session.latestScrollCommand)
        #expect(firstCmd.target == .offset(containerNodeID: 2, x: 0, y: 180))
        #expect(firstCmd.animated == true)

        host.emitOps(tabID: session.id, ops: [.scrollTo(nodeID: 2, x: .nan, y: .infinity, animated: false)])
        try? await Task.sleep(for: .milliseconds(15))
        #expect(session.latestScrollCommand?.id == firstCmd.id)

        // scrollIntoView produces a new monotonic command ID.
        host.emitOps(tabID: session.id, ops: [.scrollIntoView(nodeID: 3, anchor: .bottom, animated: false)])
        #expect(await Self.waitUntil { (session.latestScrollCommand?.id ?? 0) > firstCmd.id } == true)
        #expect(session.latestScrollCommand?.target == .node(nodeID: 3, anchor: .bottom))

        // Fresh document reset clears stale scroll commands.
        host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
        #expect(await Self.waitUntil { session.latestScrollCommand == nil } == true)

        await engine.shutdown()
    }

    #if os(macOS)
    @Test("Mounted <ScrollView> reports live scroll geometry and executes programmatic scrollTo and scrollIntoView")
    @MainActor
    func mountedScrollViewReportsGeometryAndScrollsProgrammatically() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host)
            let session = try await engine.openTab()

            var rows: [FyreSubtreeNode] = []
            for idx in 1...40 {
                let rowID = FyreNodeID(100 + idx)
                let textID = FyreNodeID(200 + idx)
                rows.append(
                    FyreSubtreeNode(
                        id: rowID,
                        kind: .element,
                        tagName: "Text",
                        attributes: [
                            "id": "row-\(idx)",
                            "style": "frame(height: 44)",
                        ],
                        children: [FyreSubtreeNode(id: textID, kind: .text, textValue: "Row #\(idx)")]
                    )
                )
            }

            let doc = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [
                    FyreSubtreeNode(
                        id: 2,
                        kind: .element,
                        tagName: "ScrollView",
                        children: [
                            FyreSubtreeNode(
                                id: 3,
                                kind: .element,
                                tagName: "VStack",
                                attributes: ["spacing": "0"],
                                children: rows
                            ),
                        ]
                    ),
                ]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let hosting = NSHostingView(rootView: FyreView(session: session).frame(width: 320, height: 220))
            hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 220)
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 320, height: 220),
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

            // 1. Live ScrollView reports real contentHeight > viewportHeight into GeometrySnapshot.
            let initialScrollReported = await Self.waitUntil {
                guard let metrics = session.geometry.scrollPosition(for: 2) else { return false }
                return metrics.contentHeight > metrics.viewportHeight && metrics.viewportHeight > 100
            }
            #expect(initialScrollReported == true)
            #expect(await Self.waitUntil { host.layoutUpdateCount >= 1 } == true)

            // 2. Programmatic scrollTo updates scroll offset cleanly and notifies layout update.
            host.emitOps(tabID: session.id, ops: [.scrollTo(nodeID: 2, x: 0, y: 300, animated: false)])
            let scrolledByOffset = await Self.waitUntil {
                (session.geometry.scrollPosition(for: 2)?.offsetY ?? 0) > 100
            }
            #expect(scrolledByOffset == true)

            // 3. Programmatic scrollIntoView scrolls to the bottom item (#row-40, nodeID 140).
            host.emitOps(tabID: session.id, ops: [.scrollIntoView(nodeID: 140, anchor: .bottom, animated: false)])
            let scrolledToBottom = await Self.waitUntil {
                (session.geometry.scrollPosition(for: 2)?.offsetY ?? 0) > 800
            }
            #expect(scrolledToBottom == true)

            // 4. Off-MainActor concurrent GeometrySnapshot reads while scrolling succeed without deadlock.
            let geometry = session.geometry
            let bgReadsSucceeded = await Task.detached {
                for _ in 0..<250 {
                    _ = geometry.layoutBox(for: 2)
                    _ = geometry.clientRects(for: 2)
                    _ = geometry.scrollPosition(for: 2)
                    _ = geometry.hitTest(x: 40, y: 40)
                    _ = geometry.isRendered(2)
                    _ = geometry.viewport()
                }
                return true
            }.value
            #expect(bgReadsSucceeded == true)
            #expect(session.debugDiagnostics.isEmpty)

            await engine.shutdown()
        }
    }
    #endif
}
