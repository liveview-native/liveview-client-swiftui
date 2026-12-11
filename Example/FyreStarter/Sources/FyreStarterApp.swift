import Foundation
import SwiftUI
import FyreBridge
import FyreSwiftUI

/// Minimal SwiftUI entry point showing how to boot `FyreEngine` with app-bundled VML §3.3
/// lifecycle templates, wire `FyreReachabilityMonitor` for PWA-aware offline handling,
/// and mount a live `FyreView` in under 40 lines of Swift 6.
@main
struct FyreStarterApp: App {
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
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 540, height: 660)
        #endif
    }
}
