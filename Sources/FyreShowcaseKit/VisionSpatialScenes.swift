#if os(visionOS)
import Foundation
import Observation
import SwiftUI
import Synchronization
import FyreBridge
import FyreSwiftUI

/// Isolated controller backing a dedicated visionOS volumetric or immersive Fyre scene,
/// demonstrating live `spatial=volume` / `spatial=immersive` RFC 9110 `Accept` negotiation.
@Observable
@MainActor
private final class VisionSpatialSceneController {
    let host: LocalVMLMockHost
    let engine: FyreEngine
    let initialURL: URL
    let spatialMode: FyreSpatialMode

    private struct MutableSceneState: Sendable {
        var rotationDegrees: Int = 25
        var paletteIndex: Int = 0
    }

    private final class SceneStateBox: Sendable {
        private let lock = Mutex(MutableSceneState())

        func read() -> MutableSceneState {
            lock.withLock { $0 }
        }

        func mutate(_ body: (inout MutableSceneState) -> Void) {
            lock.withLock { body(&$0) }
        }
    }

    @ObservationIgnored
    private let sceneState = SceneStateBox()

    init(spatialMode: FyreSpatialMode) {
        self.spatialMode = spatialMode
        let localHost = LocalVMLMockHost()
        let url = (spatialMode == .volume)
            ? ShowcaseFixtures.visionVolumeURL
            : ShowcaseFixtures.visionImmersiveURL
        self.initialURL = url

        let stateBox = self.sceneState
        localHost.registerDynamicRoute(url.path) { _, acceptHeader, parsed in
            let snapshot = stateBox.read()
            switch spatialMode {
            case .volume:
                return ShowcaseFixtures.visionVolumeVML(
                    acceptHeader: acceptHeader,
                    parsed: parsed,
                    rotationDegrees: snapshot.rotationDegrees,
                    paletteIndex: snapshot.paletteIndex
                )
            case .immersive, .window:
                return ShowcaseFixtures.visionImmersiveVML(
                    acceptHeader: acceptHeader,
                    parsed: parsed,
                    paletteIndex: snapshot.paletteIndex
                )
            }
        }

        localHost.onInput { host, tabID, event in
            guard case let .activate(nodeID) = event,
                  let root = host.currentRoot(for: tabID),
                  let tapped = ShowcaseFixtures.findNode(withID: nodeID, in: root),
                  let elementID = tapped.attributes["id"] else {
                return
            }

            switch elementID {
            case "btn-vol-rotate":
                stateBox.mutate { $0.rotationDegrees = ($0.rotationDegrees + 45) % 360 }
                Task { await host.reload(tabID: tabID) }
            case "btn-vol-palette", "vol-cube", "imm-sun":
                stateBox.mutate { $0.paletteIndex = ($0.paletteIndex + 1) % 4 }
                Task { await host.reload(tabID: tabID) }
            default:
                break
            }
        }

        self.host = localHost
        self.engine = FyreEngine(host: localHost, registry: .standard())
    }
}

/// Interactive visionOS Volumetric Window (`WindowGroup(.volumetric)`) rendered purely from
/// VML negotiated with `Accept: text/swiftui+vml; target=visionos; ...; spatial=volume`.
@MainActor
public struct VisionVolumeShowcaseView: View {
    @State private var controller = VisionSpatialSceneController(spatialMode: .volume)

    public init() {}

    public var body: some View {
        FyreView(url: controller.initialURL, engine: controller.engine)
            .environment(\.fyreSpatialMode, .volume)
            .task {
                var initial = FyreClientProfile.currentSystemDefault(target: .visionos, spatial: .volume)
                initial.spatial = .volume
                controller.engine.setClientProfile(initial)
                try? await controller.engine.start()
            }
    }
}

/// Interactive visionOS `ImmersiveSpace` scene rendered purely from VML negotiated with
/// `Accept: text/swiftui+vml; target=visionos; ...; spatial=immersive`.
@MainActor
public struct VisionImmersiveShowcaseView: View {
    @State private var controller = VisionSpatialSceneController(spatialMode: .immersive)

    public init() {}

    public var body: some View {
        FyreView(url: controller.initialURL, engine: controller.engine)
            .environment(\.fyreSpatialMode, .immersive)
            .task {
                var initial = FyreClientProfile.currentSystemDefault(target: .visionos, spatial: .immersive)
                initial.spatial = .immersive
                controller.engine.setClientProfile(initial)
                try? await controller.engine.start()
            }
    }
}
#endif
