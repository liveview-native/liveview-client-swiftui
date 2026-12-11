//
//  RealityView.swift
//  FyreSwiftUI
//

#if os(visionOS)
import Foundation
import RealityKit
import SwiftUI
import UIKit
import FyreBridge

/// Declarative 3D entity specification derived from child VML elements inside `<RealityView>`.
private struct FyreSpatialEntitySpec: Equatable, Sendable {
    enum GeometryKind: Equatable, Sendable {
        case box(width: Float, height: Float, depth: Float, cornerRadius: Float)
        case sphere(radius: Float)
        case cylinder(height: Float, radius: Float)
        case cone(height: Float, radius: Float)
        case text3D(text: String, depth: Float, fontSize: Float)
    }

    let nodeID: FyreNodeID
    let geometry: GeometryKind
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat
    let metallic: Bool
    let roughness: Float
    let position: SIMD3<Float>
    let rotationDegrees: SIMD3<Float>
    let scale: SIMD3<Float>
    let interactive: Bool

    var materialNeedsRebuildComparisonKey: MaterialKey {
        MaterialKey(red: red, green: green, blue: blue, alpha: alpha, metallic: metallic, roughness: roughness)
    }

    struct MaterialKey: Equatable, Sendable {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let alpha: CGFloat
        let metallic: Bool
        let roughness: Float
    }
}

/// RealityKit component storing the last applied ``FyreSpatialEntitySpec`` on a managed entity
/// so `RealityView` updates diff transforms, meshes, and materials without mutating SwiftUI state.
private struct FyreSpatialSpecComponent: Component {
    var spec: FyreSpatialEntitySpec
}

/// Renders declarative 3D RealityKit scenes directly from VML child shape primitives on visionOS.
///
/// ## Supported 3D Child Elements
/// * `<Box width="0.16" height="0.16" depth="0.16" cornerRadius="0.02" color="#38BDF8" metallic="true" roughness="0.2" x="0" y="0" z="0" rotationX="0" rotationY="30" rotationZ="0" scale="1" />`
/// * `<Sphere radius="0.09" color="#A855F7" ... />`
/// * `<Cylinder height="0.18" radius="0.05" color="#F97316" ... />`
/// * `<Cone height="0.18" radius="0.07" color="#22C55E" ... />`
/// * `<Text3D text="Fyre" depth="0.012" fontSize="0.045" color="#FFFFFF" ... />`
///
/// Spatial taps on any interactive child entity dispatch `FyreTabSession.activate(_:)` for that
/// child element's `FyreNodeID`.
@MainActor
struct RealityView: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var childEntityNodes: [(node: FyreNode, spec: FyreSpatialEntitySpec)] {
        var collected: [(FyreNode, FyreSpatialEntitySpec)] = []
        collectEntities(from: node.children, into: &collected)
        return collected
    }

    var body: some View {
        let entries = childEntityNodes
        let specs = entries.map(\.spec)
        let nodesByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.node.id, $0.node) })

        RealityKit.RealityView { content in
            Self.syncEntities(specs: specs, in: content)
        } update: { content in
            Self.syncEntities(specs: specs, in: content)
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    guard let rawID = FyreNodeID(value.entity.name),
                          let targetNode = nodesByID[rawID] else {
                        return
                    }
                    FyreControlHelpers.activate(
                        targetNode,
                        session: activeSession,
                        fyreContext: fyreContext,
                        isFrozenSnapshot: isFrozenSnapshot
                    )
                }
        )
    }

    private func collectEntities(
        from children: [FyreNode],
        into output: inout [(FyreNode, FyreSpatialEntitySpec)]
    ) {
        for child in children {
            guard child.kind == .element else { continue }
            if child.tagName == "Group" {
                collectEntities(from: child.children, into: &output)
                continue
            }
            if let spec = Self.makeSpec(for: child) {
                output.append((child, spec))
            }
        }
    }

    private static func makeSpec(for child: FyreNode) -> FyreSpatialEntitySpec? {
        let geometry: FyreSpatialEntitySpec.GeometryKind
        switch child.tagName {
        case "Box":
            let size = clampedPositiveFloat(child.attributeValue(for: "size"), default: 0.14)
            let w = clampedPositiveFloat(child.attributeValue(for: "width"), default: size)
            let h = clampedPositiveFloat(child.attributeValue(for: "height"), default: size)
            let d = clampedPositiveFloat(child.attributeValue(for: "depth"), default: size)
            let maxCorner = min(w, min(h, d)) * 0.45
            let rawCorner = clampedFloat(child.attributeValue(for: "cornerRadius"), default: 0.012, min: 0, max: maxCorner)
            geometry = .box(width: w, height: h, depth: d, cornerRadius: rawCorner)

        case "Sphere":
            let r = clampedPositiveFloat(child.attributeValue(for: "radius"), default: 0.08)
            geometry = .sphere(radius: r)

        case "Cylinder":
            let h = clampedPositiveFloat(child.attributeValue(for: "height"), default: 0.16)
            let r = clampedPositiveFloat(child.attributeValue(for: "radius"), default: 0.055)
            geometry = .cylinder(height: h, radius: r)

        case "Cone":
            let h = clampedPositiveFloat(child.attributeValue(for: "height"), default: 0.16)
            let r = clampedPositiveFloat(child.attributeValue(for: "radius"), default: 0.07)
            geometry = .cone(height: h, radius: r)

        case "Text3D":
            let attrText = child.attributeValue(for: "text")
            let childText = child.children
                .filter { $0.kind == .text }
                .map(\.textValue)
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedText = (attrText?.isEmpty == false ? attrText! : childText)
            let safeText = resolvedText.isEmpty ? "Fyre" : String(resolvedText.prefix(64))
            let depth = clampedFloat(child.attributeValue(for: "depth"), default: 0.012, min: 0.002, max: 0.25)
            let fontSize = clampedFloat(child.attributeValue(for: "fontSize"), default: 0.045, min: 0.01, max: 0.5)
            geometry = .text3D(text: safeText, depth: depth, fontSize: fontSize)

        default:
            return nil
        }

        let rgba = child.attributeValue(for: "color").flatMap { FyreCSSColor.parseRGBA(from: $0) }
            ?? (r: 0.22, g: 0.74, b: 0.97, a: 1.0)
        let metallic = parseBool(child.attributeValue(for: "metallic"), default: false)
        let roughness = clampedFloat(child.attributeValue(for: "roughness"), default: 0.28, min: 0.0, max: 1.0)

        let px = clampedFloat(child.attributeValue(for: "x"), default: 0, min: -20, max: 20)
        let py = clampedFloat(child.attributeValue(for: "y"), default: 0, min: -20, max: 20)
        let pz = clampedFloat(child.attributeValue(for: "z"), default: 0, min: -20, max: 20)

        let rx = clampedFloat(child.attributeValue(for: "rotationX"), default: 0, min: -3600, max: 3600)
        let ry = clampedFloat(child.attributeValue(for: "rotationY"), default: 0, min: -3600, max: 3600)
        let rz = clampedFloat(child.attributeValue(for: "rotationZ"), default: 0, min: -3600, max: 3600)

        let uniformScale = clampedFloat(child.attributeValue(for: "scale"), default: 1.0, min: 0.01, max: 10.0)
        let sx = clampedFloat(child.attributeValue(for: "scaleX"), default: uniformScale, min: 0.01, max: 10.0)
        let sy = clampedFloat(child.attributeValue(for: "scaleY"), default: uniformScale, min: 0.01, max: 10.0)
        let sz = clampedFloat(child.attributeValue(for: "scaleZ"), default: uniformScale, min: 0.01, max: 10.0)

        let interactive = parseBool(child.attributeValue(for: "interactive"), default: true)

        return FyreSpatialEntitySpec(
            nodeID: child.id,
            geometry: geometry,
            red: rgba.r,
            green: rgba.g,
            blue: rgba.b,
            alpha: rgba.a,
            metallic: metallic,
            roughness: roughness,
            position: SIMD3<Float>(px, py, pz),
            rotationDegrees: SIMD3<Float>(rx, ry, rz),
            scale: SIMD3<Float>(sx, sy, sz),
            interactive: interactive
        )
    }

    private static func syncEntities(specs: [FyreSpatialEntitySpec], in content: RealityViewContent) {
        var existingByName: [String: ModelEntity] = [:]
        for entity in content.entities {
            if let modelEntity = entity as? ModelEntity {
                existingByName[modelEntity.name] = modelEntity
            }
        }

        let desiredNames = Set(specs.map { String($0.nodeID) })

        for (name, entity) in existingByName where !desiredNames.contains(name) {
            content.remove(entity)
        }

        for spec in specs {
            let key = String(spec.nodeID)
            if let existing = existingByName[key] {
                let previous = existing.components[FyreSpatialSpecComponent.self]?.spec
                if previous != spec {
                    updateModelEntity(existing, from: previous, to: spec)
                }
            } else {
                let entity = makeModelEntity(for: spec)
                content.add(entity)
            }
        }
    }

    private static func makeModelEntity(for spec: FyreSpatialEntitySpec) -> ModelEntity {
        let mesh = generateMesh(for: spec.geometry)
        let material = makeMaterial(for: spec)
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = String(spec.nodeID)
        applyTransform(spec, to: entity)
        configureInteraction(spec, on: entity, regenerateCollision: true)
        entity.components.set(FyreSpatialSpecComponent(spec: spec))
        return entity
    }

    private static func updateModelEntity(
        _ entity: ModelEntity,
        from previous: FyreSpatialEntitySpec?,
        to spec: FyreSpatialEntitySpec
    ) {
        let geometryChanged = previous?.geometry != spec.geometry
        let materialChanged = previous?.materialNeedsRebuildComparisonKey != spec.materialNeedsRebuildComparisonKey

        if geometryChanged || materialChanged {
            let mesh = geometryChanged
                ? generateMesh(for: spec.geometry)
                : (entity.model?.mesh ?? generateMesh(for: spec.geometry))
            let material = makeMaterial(for: spec)
            entity.model = ModelComponent(mesh: mesh, materials: [material])
        }

        applyTransform(spec, to: entity)
        configureInteraction(spec, on: entity, regenerateCollision: geometryChanged || previous?.interactive != spec.interactive)
        entity.components.set(FyreSpatialSpecComponent(spec: spec))
    }

    private static func applyTransform(_ spec: FyreSpatialEntitySpec, to entity: ModelEntity) {
        entity.position = spec.position
        let rad = spec.rotationDegrees * (.pi / 180.0)
        let qx = simd_quatf(angle: rad.x, axis: SIMD3<Float>(1, 0, 0))
        let qy = simd_quatf(angle: rad.y, axis: SIMD3<Float>(0, 1, 0))
        let qz = simd_quatf(angle: rad.z, axis: SIMD3<Float>(0, 0, 1))
        entity.orientation = qy * qx * qz
        entity.scale = spec.scale
    }

    private static func configureInteraction(
        _ spec: FyreSpatialEntitySpec,
        on entity: ModelEntity,
        regenerateCollision: Bool
    ) {
        if spec.interactive {
            if entity.components[InputTargetComponent.self] == nil {
                entity.components.set(InputTargetComponent())
            }
            if regenerateCollision {
                entity.generateCollisionShapes(recursive: false)
            }
        } else {
            entity.components.remove(InputTargetComponent.self)
            entity.components.remove(CollisionComponent.self)
        }
    }

    private static func generateMesh(for geometry: FyreSpatialEntitySpec.GeometryKind) -> MeshResource {
        switch geometry {
        case let .box(width, height, depth, cornerRadius):
            return .generateBox(size: SIMD3<Float>(width, height, depth), cornerRadius: cornerRadius)
        case let .sphere(radius):
            return .generateSphere(radius: radius)
        case let .cylinder(height, radius):
            return .generateCylinder(height: height, radius: radius)
        case let .cone(height, radius):
            return .generateCone(height: height, radius: radius)
        case let .text3D(text, depth, fontSize):
            return .generateText(
                text,
                extrusionDepth: depth,
                font: .systemFont(ofSize: CGFloat(fontSize), weight: .bold),
                containerFrame: .zero,
                alignment: .center,
                lineBreakMode: .byTruncatingTail
            )
        }
    }

    private static func makeMaterial(for spec: FyreSpatialEntitySpec) -> SimpleMaterial {
        let color = UIColor(red: spec.red, green: spec.green, blue: spec.blue, alpha: spec.alpha)
        return SimpleMaterial(
            color: color,
            roughness: .float(spec.roughness),
            isMetallic: spec.metallic
        )
    }

    private static func clampedPositiveFloat(_ raw: String?, default fallback: Float) -> Float {
        clampedFloat(raw, default: fallback, min: 0.005, max: 5.0)
    }

    private static func clampedFloat(
        _ raw: String?,
        default fallback: Float,
        min lower: Float,
        max upper: Float
    ) -> Float {
        guard let value = FyreNumberParsing.parseDouble(raw) else { return fallback }
        let f = Float(value)
        guard f.isFinite else { return fallback }
        return Swift.min(Swift.max(f, lower), upper)
    }

    private static func parseBool(_ raw: String?, default fallback: Bool) -> Bool {
        guard let raw else { return fallback }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "":
            return true
        case "false", "0", "no":
            return false
        default:
            return fallback
        }
    }
}

/// Loads and displays a 3D USDZ / Reality asset asynchronously on visionOS.
///
/// ## Attributes
/// * `url` / `src` - Remote or local URL of a `.usdz` asset.
/// * `named` - Asset name in the app bundle.
///
/// ## Templates
/// * `phase.empty` (or `placeholder`) - Shown while loading.
/// * `phase.failure` - Shown if loading fails.
@MainActor
struct Model3D: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var emptySlotName: String? {
        if node.hasTemplate("phase.empty") { return "phase.empty" }
        if node.hasTemplate("placeholder") { return "placeholder" }
        return nil
    }

    private var hasFailureSlot: Bool {
        node.hasTemplate("phase.failure")
    }

    var body: some View {
        let named = node.attributeValue(for: "named")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawURL = (node.attributeValue(for: "url") ?? node.attributeValue(for: "src"))?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let rawURL, !rawURL.isEmpty,
           let url = FyreControlHelpers.resolveURL(rawURL, relativeTo: FyreControlHelpers.activeURL(for: activeSession)) {
            RealityKit.Model3D(url: url) { phase in
                renderPhase(phase)
            }
        } else if let named, !named.isEmpty {
            RealityKit.Model3D(named: named) { phase in
                renderPhase(phase)
            }
        } else {
            failureFallbackView
                .onAppear {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .attribute,
                        code: "FYRE-ATTR-001",
                        message: "<Model3D> requires either a valid 'url' or 'named' attribute.",
                        hint: "Provide url=\"https://.../model.usdz\" or named=\"BundleModel\" on <Model3D>.",
                        node: node,
                        session: activeSession,
                        dedupeKey: "model3d-missing-source:\(node.id)",
                        deferSessionRecord: true
                    )
                }
        }
    }

    @ViewBuilder
    private func renderPhase(_ phase: Model3DPhase) -> some View {
        switch phase {
        case .empty:
            if let emptySlotName {
                node.childrenViews(in: emptySlotName, default: false)
            } else {
                SwiftUI.ProgressView()
            }
        case .success(let resolvedModel):
            resolvedModel
                .resizable()
                .scaledToFit()
        case .failure:
            failureFallbackView
        @unknown default:
            SwiftUI.EmptyView()
        }
    }

    @ViewBuilder
    private var failureFallbackView: some View {
        if hasFailureSlot {
            node.childrenViews(in: "phase.failure", default: false)
        } else {
            SwiftUI.Image(systemName: "cube.transparent")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
        }
    }
}
#endif
