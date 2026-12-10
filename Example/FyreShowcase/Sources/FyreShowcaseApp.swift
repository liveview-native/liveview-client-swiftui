import SwiftUI
import FyreShowcaseKit

/// Multiplatform Fyre SwiftUI Showcase application (iPhone, iPad, and macOS).
///
/// Renders 12 interactive VML-driven SwiftUI screens through `FyreEngine` and
/// `LocalVMLMockHost` without requiring a live Crane server.
@main
struct FyreShowcaseApp: App {
    var body: some Scene {
        WindowGroup("Fyre Showcase") {
            ShowcaseRootView()
                #if os(macOS)
                .frame(minWidth: 920, minHeight: 620)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 800)
        #endif
    }
}
