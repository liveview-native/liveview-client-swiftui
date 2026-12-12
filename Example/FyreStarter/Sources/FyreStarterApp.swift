import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#endif
import FyreBridge
import FyreSwiftUI

#if os(macOS)
private final class FyreStarterAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
}

/// Brings the SwiftUI `WindowGroup` window to the front when launched as an unbundled
/// SwiftPM executable via `swift run --package-path Example/FyreStarter`.
private struct WindowActivationAnchor: NSViewRepresentable {
    final class AnchorView: NSView {
        private var hasActivatedWindow = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !hasActivatedWindow, let window else { return }
            hasActivatedWindow = true
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    func makeNSView(context: Context) -> AnchorView {
        AnchorView()
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {}
}
#endif

/// Drives the live starter session plus interactive controls to simulate fresh-install
/// offline boots (Tier 3 bundled templates), remote `<head>` overrides (Tier 1/2),
/// PWA offline cache hits/misses, transport drops, and HTTP 503 errors.
@Observable
@MainActor
private final class StarterController {
    let host: LocalVMLMockHost
    let engine: FyreEngine
    let reachability = FyreReachabilityMonitor()

    var session: FyreTabSession?
    var isOfflineSimulated: Bool = false

    private let originKey = FyreLifecycleTemplateStore.originKey(for: StarterRoutes.homeURL) ?? "fyre://starter"

    init() {
        let host = LocalVMLMockHost()
        StarterRoutes.register(on: host)
        let bundledTemplates = (try? FyreLifecycleTemplateSet(
            vml: StarterRoutes.bundledLifecycleVML,
            source: .bundled
        )) ?? FyreLifecycleTemplateSet()
        self.host = host
        self.engine = FyreEngine(host: host, bundledLifecycleTemplates: bundledTemplates)
    }

    var activeTemplateTierLabel: String {
        let _ = engine.lifecycleTemplates.revision
        guard let template = engine.lifecycleTemplates.template(for: .disconnected, origin: originKey) else {
            return "Built-in (Tier 4)"
        }
        switch template.source {
        case .liveRemoteHead:
            return "Remote <head> (Tier 1)"
        case .cachedRemoteHead:
            return "Disk-Cached <head> (Tier 2)"
        case .bundled:
            return "App-Bundled (Tier 3)"
        case .builtIn:
            return "Built-in (Tier 4)"
        }
    }

    var connectionStateLabel: String {
        guard let session else { return "Starting" }
        switch session.connectionState {
        case .launch:
            return "Launch"
        case .connecting:
            return "Connecting"
        case .connected:
            return isOfflineSimulated ? "Connected (PWA Offline)" : "Connected"
        case .disconnected:
            return "Disconnected"
        case let .error(failure):
            if let code = failure.statusCode {
                return "HTTP \(code)"
            }
            return "Error"
        }
    }

    func bootIfNeeded() async {
        guard session == nil else { return }
        session = try? await engine.openTab(url: StarterRoutes.homeURL)
    }

    func setOffline(_ offline: Bool) {
        isOfflineSimulated = offline
        host.setSimulatedOffline(offline)
        reachability.statusOverride = offline ? .offline : .connected(interfaceKind: .wifi)
    }

    func simulateFreshOfflineInstall() async {
        engine.lifecycleTemplates.clearCachedTemplates(forOrigin: originKey)
        setOffline(true)
        if let existing = session {
            session = nil
            await engine.closeTab(existing)
        }
        session = try? await engine.openTab(url: StarterRoutes.homeURL)
    }

    func simulateColdOnlineWithCurrentCache() async {
        setOffline(false)
        if let existing = session {
            session = nil
            await engine.closeTab(existing)
        }
        session = try? await engine.openTab(url: StarterRoutes.homeURL)
    }

    func simulateConnectionState(_ state: FyreConnectionState) {
        guard let session else { return }
        host.simulateConnectionState(tabID: session.id, state: state)
    }

    func triggerHTTPError() {
        session?.navigate(to: StarterRoutes.errorURL)
    }

    func clearRemoteHeadCache() {
        engine.lifecycleTemplates.clearCachedTemplates(forOrigin: originKey)
    }
}

/// Minimal SwiftUI entry point showing `FyreEngine` with app-bundled VML §3.3 lifecycle
/// templates, remote `<head>` overrides, PWA-aware offline handling, and an interactive
/// Lifecycle Simulator toolbar.
@main
struct FyreStarterApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(FyreStarterAppDelegate.self) private var appDelegate
    #endif

    @State private var controller = StarterController()

    var body: some Scene {
        WindowGroup("Fyre Starter") {
            VStack(spacing: 0) {
                Group {
                    if let session = controller.session {
                        FyreView(session: session, reachability: controller.reachability)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                LifecycleSimulatorBar(controller: controller)
            }
            .task {
                await controller.bootIfNeeded()
            }
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 620)
            .background(WindowActivationAnchor().frame(width: 0, height: 0))
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 580, height: 740)
        #endif
    }
}

private struct LifecycleSimulatorBar: View {
    let controller: StarterController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(
                    controller.isOfflineSimulated ? "Offline" : "Online",
                    systemImage: controller.isOfflineSimulated ? "wifi.slash" : "wifi"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(controller.isOfflineSimulated ? .orange : .green)

                Text("•")
                    .foregroundStyle(.tertiary)

                Text(controller.connectionStateLabel)
                    .font(.caption.weight(.medium))

                Text("•")
                    .foregroundStyle(.tertiary)

                Text(controller.activeTemplateTierLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(
                        controller.activeTemplateTierLabel.contains("Tier 3") ? .orange : .purple
                    )

                Spacer()

                Toggle(
                    "Offline",
                    isOn: Binding(
                        get: { controller.isOfflineSimulated },
                        set: { controller.setOffline($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                Text("Offline")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button("Cold Install (Offline)") {
                        Task { await controller.simulateFreshOfflineInstall() }
                    }
                    .tint(.orange)

                    Button("Launch") {
                        controller.simulateConnectionState(.launch)
                    }

                    Button("Connecting") {
                        controller.simulateConnectionState(.connecting)
                    }

                    Button("Disconnected") {
                        controller.simulateConnectionState(
                            .disconnected(reason: "Simulated socket disconnect")
                        )
                    }

                    Button("HTTP 503") {
                        controller.triggerHTTPError()
                    }
                    .tint(.red)

                    Button("Connected") {
                        controller.setOffline(false)
                        if controller.session?.hasRenderedBody == true {
                            controller.simulateConnectionState(.connected)
                        } else {
                            Task { await controller.simulateColdOnlineWithCurrentCache() }
                        }
                    }
                    .tint(.green)

                    Button("Clear <head> Cache") {
                        controller.clearRemoteHeadCache()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
