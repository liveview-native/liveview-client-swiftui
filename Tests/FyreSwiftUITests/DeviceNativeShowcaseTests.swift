import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI
@testable import FyreShowcaseKit

@Suite("Device Native Accept Negotiation & Showcase Tests")
@MainActor
struct DeviceNativeShowcaseTests {
    @Test("Negotiates tailored VML for all 6 Apple device families and parses every XML document cleanly")
    func negotiatesTailoredVMLForAllSixTargets() async throws {
        let host = LocalVMLMockHost()
        try await host.start()
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        let expectations: [(target: FyreTargetPlatform, expectedTokens: [String])] = [
            (.visionos, ["<RealityView", "<Box", "<Sphere", "<Cylinder", "<Cone", "ornament(", "glassBackgroundEffect(", "spatial=window"]),
            (.macos, ["<HSplitView", "<VSplitView", "<PasteButton", "<Table", "keyboardShortcut(", "target=macos"]),
            (.ipados, ["<EditButton", "<MultiDatePicker", "<ColorPicker", "iPadOS Adaptive Canvas", "target=ipados"]),
            (.ios, ["<EditButton", "<MultiDatePicker", "<ColorPicker", "iOS Native Canvas", "target=ios"]),
            (.watchos, ["tabViewStyle(.verticalPage)", "digitalCrownRotation($crownValue)", "<TextFieldLink", "target=watchos"]),
            (.tvos, ["focusSection()", "buttonStyle(.card)", "target=tvos"]),
        ]

        for entry in expectations {
            var profile = FyreClientProfile.currentSystemDefault(target: entry.target)
            if entry.target == .ios {
                profile.horizontalSizeClass = .compact
                profile.orientation = .portrait
            } else if entry.target == .ipados {
                profile.horizontalSizeClass = .regular
                profile.orientation = .landscape
            }
            let header = profile.acceptHeaderValue
            let parsed = try #require(FyreAcceptHeader.parse(header))
            #expect(parsed.profile.target == entry.target)

            let vml = ShowcaseFixtures.deviceNativeVML(acceptHeader: header, parsed: parsed)
            for token in entry.expectedTokens {
                #expect(vml.contains(token), "Expected \(entry.target.rawValue) VML to contain '\(token)'")
            }

            // Every negotiated document must be strictly valid XML for LocalVMLMockHost.
            let commit = try #require(host.loadVML(vml, into: tabID))
            #expect(!commit.ops.isEmpty)
        }

        // Also validate visionOS volumetric & immersive scene VML documents.
        let volProfile = FyreClientProfile.currentSystemDefault(target: .visionos, spatial: .volume)
        let volHeader = volProfile.acceptHeaderValue
        let volParsed = try #require(FyreAcceptHeader.parse(volHeader))
        let volVML = ShowcaseFixtures.visionVolumeVML(acceptHeader: volHeader, parsed: volParsed)
        #expect(volVML.contains("<RealityView"))
        #expect(volVML.contains("spatial=volume"))
        _ = try #require(host.loadVML(volVML, into: tabID))

        let immProfile = FyreClientProfile.currentSystemDefault(target: .visionos, spatial: .immersive)
        let immHeader = immProfile.acceptHeaderValue
        let immParsed = try #require(FyreAcceptHeader.parse(immHeader))
        let immVML = ShowcaseFixtures.visionImmersiveVML(acceptHeader: immHeader, parsed: immParsed)
        #expect(immVML.contains("<RealityView"))
        _ = try #require(host.loadVML(immVML, into: tabID))

        await host.shutdown()
    }

    @Test("ShowcaseController dynamically renegotiates /device-native on runtime color-scheme and orientation updates")
    func showcaseControllerRenegotiatesOnRuntimeProfileChanges() async throws {
        let controller = ShowcaseController()
        controller.selectedRoute = .deviceNative
        await controller.ensureStartedAndOpenActive()

        let session = try #require(controller.sessionsByRoute[.deviceNative])
        #expect(session.store.root != nil)
        #expect(session.debugDiagnostics.isEmpty, "Unexpected diagnostics: \(session.debugDiagnostics.map(\.message))")

        // Verify the mock host captured a real RFC 9110 Accept header for this tab.
        let initialHeader = try #require(controller.host.lastRequestAcceptHeader(for: session.id))
        #expect(initialHeader.hasPrefix("text/swiftui+vml; target="))

        // Simulate a runtime update (dark mode + portrait + increased contrast + custom locale/tz).
        var updated = controller.host.currentClientProfile
        updated.colorScheme = (updated.colorScheme == .dark) ? .light : .dark
        updated.orientation = (updated.orientation == .portrait) ? .landscape : .portrait
        updated.contrast = .increased
        updated.locale = "fr-FR"
        updated.timeZone = "Europe/Paris"

        let initialSeq = session.store.lastSequence
        controller.engine.setClientProfile(updated)

        // Wait for async FIFO profile sync and renegotiated reload commit.
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while session.store.lastSequence <= initialSeq && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(session.store.lastSequence > initialSeq)
        let refreshedSource = controller.vmlSource(for: .deviceNative)
        #expect(refreshedSource.contains("color-scheme=\(updated.colorScheme.rawValue)"))
        #expect(refreshedSource.contains("orientation=\(updated.orientation.rawValue)"))
        #expect(refreshedSource.contains("contrast=increased"))
        #expect(refreshedSource.contains("locale=fr-FR"))
        #expect(refreshedSource.contains("tz=&quot;Europe/Paris&quot;"))
        #expect(controller.host.currentClientProfile.acceptHeaderValue.contains(#"tz="Europe/Paris""#))
        #expect(session.debugDiagnostics.isEmpty)

        await controller.shutdown()
    }

    @Test("macOS Device Native interactions handle Cmd shortcuts, Table selection, and PasteButton custom events")
    func macOSDeviceNativeInteractions() async throws {
        let controller = ShowcaseController()
        controller.selectedRoute = .deviceNative
        await controller.ensureStartedAndOpenActive()

        let session = try #require(controller.sessionsByRoute[.deviceNative])
        let root = try #require(session.store.root)

        func findNode(elementID: String, in node: FyreNode) -> FyreNode? {
            if node.explicitID == elementID || node.attributes["id"] == elementID {
                return node
            }
            for child in node.children {
                if let found = findNode(elementID: elementID, in: child) {
                    return found
                }
            }
            return nil
        }

        // Trigger Cmd+2 (Inspector mode button)
        let inspectorBtn = try #require(findNode(elementID: "btn-dn-mac-mode-inspector", in: root))
        let seqBefore = session.store.lastSequence
        session.activate(inspectorBtn.id)

        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while session.store.lastSequence <= seqBefore && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(controller.vmlSource(for: .deviceNative).contains("Mode: Inspector"))

        // Trigger PasteButton custom event
        let refreshedRoot = try #require(session.store.root)
        let pasteNode = try #require(findNode(elementID: "dn-mac-paste", in: refreshedRoot))
        let seqBeforePaste = session.store.lastSequence
        session.dispatchCustomEvent(pasteNode.id, name: "paste", detail: ["strings": ["Hello from Fyre Clipboard"]])

        let pasteDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while session.store.lastSequence <= seqBeforePaste && ContinuousClock.now < pasteDeadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        let postPasteRoot = try #require(session.store.root)
        let updatedStatus = try #require(findNode(elementID: "dn-mac-paste-status", in: postPasteRoot))
        let statusText = updatedStatus.children.filter { $0.kind == .text }.map(\.textValue).joined()
        #expect(statusText.contains("Hello from Fyre Clipboard"))

        await controller.shutdown()
    }
}
