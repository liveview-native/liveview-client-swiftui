import SwiftUI
#if os(macOS)
import AppKit
#endif
import FyreShowcaseKit

#if os(macOS)
private final class FyrePreviewAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }
}
#endif

/// SwiftPM command-line entry point (`swift run FyrePreviewApp`) hosting the
/// full 12-screen Fyre SwiftUI Showcase.
///
/// For a full `.app` bundle (with zero unbundled AppKit warnings) or iPhone/iPad
/// Simulator launches, use `./scripts/run-showcase.sh`.
@main
struct FyrePreviewApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(FyrePreviewAppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        WindowGroup("Fyre SwiftUI Showcase") {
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
