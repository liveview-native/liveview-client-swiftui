import Foundation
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

/// Minimal SwiftUI entry point showing how to boot `FyreEngine` with app-bundled VML §3.3
/// lifecycle templates, wire `FyreReachabilityMonitor` for PWA-aware offline handling,
/// and mount a live `FyreView`.
@main
struct FyreStarterApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(FyreStarterAppDelegate.self) private var appDelegate
    #endif

    @State private var engine: FyreEngine
    @State private var reachability = FyreReachabilityMonitor()

    init() {
        let host = LocalVMLMockHost()
        StarterRoutes.register(on: host)
        let bundledTemplates = (try? FyreLifecycleTemplateSet(
            vml: StarterRoutes.bundledLifecycleVML,
            source: .bundled
        )) ?? FyreLifecycleTemplateSet()
        _engine = State(initialValue: FyreEngine(host: host, bundledLifecycleTemplates: bundledTemplates))
    }

    var body: some Scene {
        WindowGroup("Fyre Starter") {
            FyreView(url: StarterRoutes.homeURL, engine: engine, reachability: reachability)
                #if os(macOS)
                .frame(minWidth: 460, minHeight: 540)
                .background(WindowActivationAnchor().frame(width: 0, height: 0))
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 540, height: 660)
        #endif
    }
}
