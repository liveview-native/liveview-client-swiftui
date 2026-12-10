import Foundation
import Observation
import SwiftUI
import FyreShowcaseKit

#if os(watchOS)
/// Shared test-host view slot allowing `FyreShowcaseWatchTests` to mount live SwiftUI
/// views (`ShowcaseRootView`, `FyreView`) inside the real watchOS `WindowGroup` scene.
@Observable
@MainActor
final class FyreWatchTestHostSlot {
    static let shared = FyreWatchTestHostSlot()
    var viewID: UUID = UUID()
    var hostedView: AnyView?

    func mount<V: View>(_ view: V) {
        viewID = UUID()
        hostedView = AnyView(view)
    }

    func unmount() {
        hostedView = nil
        viewID = UUID()
    }
}
#endif

/// Multiplatform Fyre SwiftUI Showcase application (iPhone, iPad, Mac, Vision Pro, Apple TV, Apple Watch).
///
/// Renders 12 interactive VML-driven SwiftUI screens through `FyreEngine` and
/// `LocalVMLMockHost` without requiring a live Crane server.
@main
struct FyreShowcaseApp: App {
    /// Avoid booting a redundant background `ShowcaseController` when Xcode launches
    /// this app solely as the `TEST_HOST` for `FyreShowcaseTests` / `FyreShowcaseWatchTests`.
    private static var isRunningUnitTests: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil
            || env["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    var body: some Scene {
        WindowGroup("Fyre Showcase") {
            if Self.isRunningUnitTests {
                #if os(watchOS)
                if let hosted = FyreWatchTestHostSlot.shared.hostedView {
                    hosted.id(FyreWatchTestHostSlot.shared.viewID)
                } else {
                    Color.clear
                }
                #else
                Color.clear
                #endif
            } else {
                ShowcaseRootView()
                    #if os(macOS)
                    .frame(minWidth: 920, minHeight: 620)
                    #endif
            }
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 800)
        #endif
    }
}
