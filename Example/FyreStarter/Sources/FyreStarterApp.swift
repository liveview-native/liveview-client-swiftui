import Foundation
import SwiftUI
import FyreBridge
import FyreSwiftUI

/// Minimal SwiftUI entry point showing how to boot `FyreEngine`, register local VML
/// routes (static + RFC 9110 `Accept`-negotiated dynamic + declarative `<FontFace>`),
/// and mount a live `FyreView` in under 50 lines of Swift 6.
@main
struct FyreStarterApp: App {
    @State private var engine: FyreEngine

    init() {
        let host = LocalVMLMockHost()
        StarterRoutes.register(on: host)
        _engine = State(initialValue: FyreEngine(host: host))
    }

    var body: some Scene {
        WindowGroup("Fyre Starter") {
            FyreView(url: StarterRoutes.homeURL, engine: engine)
                #if os(macOS)
                .frame(minWidth: 460, minHeight: 540)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 540, height: 660)
        #endif
    }
}
