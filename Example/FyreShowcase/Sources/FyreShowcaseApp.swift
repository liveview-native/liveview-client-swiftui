import Foundation
import Observation
import SwiftUI
import FyreBridge
import FyreSwiftUI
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
/// Renders interactive VML-driven SwiftUI screens — including RFC 9110 `Accept: text/swiftui+vml`
/// content-negotiated device-native views, visionOS Volumetric windows, and ImmersiveSpace scenes —
/// through `FyreEngine` and `LocalVMLMockHost` without requiring a live Crane server.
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
                    #elseif os(visionOS)
                    .environment(\.fyreSpatialMode, .window)
                    #endif
            }
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 800)
        #endif

        #if os(visionOS)
        WindowGroup("Fyre 3D Volume", id: "fyre-volume") {
            VisionVolumeShowcaseView()
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.65, height: 0.55, depth: 0.55, in: .meters)

        ImmersiveSpace(id: "fyre-immersive") {
            VisionImmersiveShowcaseView()
        }
        #endif
    }
}
