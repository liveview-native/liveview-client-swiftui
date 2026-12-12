import CryptoKit
import Foundation
import Observation
import os
import SwiftUI
import FyreBridge

// MARK: - Lifecycle Template Types

/// Provenance of a resolved VML §3.3 `<head>` lifecycle template.
public enum FyreLifecycleTemplateSource: String, Sendable, Equatable, Hashable, Codable {
    /// Extracted from the current session's live remote `<head>` document.
    case liveRemoteHead
    /// Restored from the per-origin on-disk `<head>` lifecycle cache.
    case cachedRemoteHead
    /// Provided by the host app bundle or engine initializer.
    case bundled
    /// Minimal built-in SwiftUI fallback rendered when no template is configured.
    case builtIn
}

/// Local native actions handled inside VML §3.3 `<head>` lifecycle templates
/// via `<Button action="retry|reload|back">` without round-tripping through JS/engine DOM.
public enum FyreLifecycleLocalAction: String, Sendable, Equatable, Hashable {
    case retry
    case reload
    case back
}

/// Errors raised when loading bundled VML §3.3 lifecycle templates.
public enum FyreLifecycleTemplateError: Error, LocalizedError, Sendable, Equatable {
    case resourceNotFound(resource: String, extension: String)

    public var errorDescription: String? {
        switch self {
        case let .resourceNotFound(resource, ext):
            if ext.isEmpty {
                return "Bundled VML lifecycle template resource '\(resource)' was not found."
            }
            return "Bundled VML lifecycle template resource '\(resource).\(ext)' was not found."
        }
    }
}

/// A parsed VML §3.3 `<head>` lifecycle template ready for isolated SwiftUI rendering
/// and canonical per-origin disk caching.
public struct FyreLifecycleTemplate: Sendable, Equatable {
    public let kind: FyreLifecycleTemplateKind
    public let presentation: FyreLifecyclePresentation
    public let vml: String
    public let subtree: FyreSubtreeNode
    public let source: FyreLifecycleTemplateSource

    public init(
        kind: FyreLifecycleTemplateKind,
        presentation: FyreLifecyclePresentation,
        vml: String,
        subtree: FyreSubtreeNode,
        source: FyreLifecycleTemplateSource
    ) {
        self.kind = kind
        self.presentation = presentation
        self.vml = vml
        self.subtree = subtree
        self.source = source
    }

    func withSource(_ newSource: FyreLifecycleTemplateSource) -> FyreLifecycleTemplate {
        FyreLifecycleTemplate(
            kind: kind,
            presentation: presentation,
            vml: vml,
            subtree: subtree,
            source: newSource
        )
    }
}

/// Structured `<head>` metadata extracted from a live VML document root.
public struct FyreHeadExtractionResult: Sendable, Equatable {
    public let templates: FyreLifecycleTemplateSet
    public let fontFaces: [FyreFontFaceDescriptor]
    public let styleURLs: [String]
    public let hasHeadElement: Bool

    public init(
        templates: FyreLifecycleTemplateSet = FyreLifecycleTemplateSet(),
        fontFaces: [FyreFontFaceDescriptor] = [],
        styleURLs: [String] = [],
        hasHeadElement: Bool = false
    ) {
        self.templates = templates
        self.fontFaces = fontFaces
        self.styleURLs = styleURLs
        self.hasHeadElement = hasHeadElement
    }
}

// MARK: - Lifecycle Template Set & VML §3.3.1 Head Extraction

/// Collection of VML §3.3 lifecycle templates keyed by ``FyreLifecycleTemplateKind``.
public struct FyreLifecycleTemplateSet: Sendable, Equatable {
    public private(set) var templates: [FyreLifecycleTemplateKind: FyreLifecycleTemplate]

    public var isEmpty: Bool {
        templates.isEmpty
    }

    public subscript(_ kind: FyreLifecycleTemplateKind) -> FyreLifecycleTemplate? {
        templates[kind]
    }

    public init(templates: [FyreLifecycleTemplateKind: FyreLifecycleTemplate] = [:]) {
        self.templates = templates
    }

    /// Parses VML markup into a ``FyreLifecycleTemplateSet``.
    ///
    /// - When a `<head>` element exists (directly under the document or directly under `<vml>`),
    ///   inspects **only** direct element children of `<head>` carrying `template="launch|connecting|disconnected|error"`.
    /// - When neither `<head>` nor `<vml>` is present (convenience for standalone bundled fragments),
    ///   inspects top-level element children carrying `template="launch|connecting|disconnected|error"`.
    /// - Strips the `template` attribute from each stored root ``FyreSubtreeNode`` so `NodeView`
    ///   renders the root directly, while preserving `template` and `presentation` in ``FyreLifecycleTemplate/vml``
    ///   for canonical disk-cache round-trips.
    public init(vml: String, source: FyreLifecycleTemplateSource = .bundled) throws {
        var nextID: FyreNodeID = 1
        let document = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        let topLevelElements = document.children.filter { $0.kind == .element }

        let headElement = Self.findHeadElement(in: topLevelElements)
        let hasVMLElement = topLevelElements.contains { $0.tagName == "vml" }

        let candidates: [FyreSubtreeNode]
        if let headElement {
            candidates = headElement.children
        } else if !hasVMLElement {
            candidates = topLevelElements
        } else {
            candidates = []
        }

        var extracted: [FyreLifecycleTemplateKind: FyreLifecycleTemplate] = [:]
        for element in candidates where element.kind == .element {
            guard let rawKind = element.attributes["template"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let kind = FyreLifecycleTemplateKind(rawValue: rawKind)
            else {
                continue
            }

            let presentation = Self.parsePresentation(element.attributes["presentation"])

            var renderAttributes = element.attributes
            renderAttributes.removeValue(forKey: "template")
            let renderSubtree = FyreSubtreeNode(
                id: element.id,
                kind: element.kind,
                tagName: element.tagName,
                textValue: element.textValue,
                attributes: renderAttributes,
                controlState: element.controlState,
                interactionStates: element.interactionStates,
                children: element.children
            )

            var canonicalAttributes = element.attributes
            canonicalAttributes["template"] = kind.rawValue
            let canonicalSubtree = FyreSubtreeNode(
                id: element.id,
                kind: element.kind,
                tagName: element.tagName,
                textValue: element.textValue,
                attributes: canonicalAttributes,
                controlState: element.controlState,
                interactionStates: element.interactionStates,
                children: element.children
            )
            let canonicalVML = LocalVMLSerializer.serialize(canonicalSubtree)

            extracted[kind] = FyreLifecycleTemplate(
                kind: kind,
                presentation: presentation,
                vml: canonicalVML,
                subtree: renderSubtree,
                source: source
            )
        }

        self.templates = extracted
    }

    /// Loads bundled VML lifecycle templates from `bundle`.
    public static func fromBundle(
        _ bundle: Bundle = .main,
        resource: String,
        withExtension ext: String = "vml"
    ) throws -> FyreLifecycleTemplateSet {
        let normalizedExtension = ext.isEmpty ? nil : ext
        guard let url = bundle.url(forResource: resource, withExtension: normalizedExtension) else {
            throw FyreLifecycleTemplateError.resourceNotFound(resource: resource, extension: ext)
        }
        let vml = try String(contentsOf: url, encoding: .utf8)
        return try FyreLifecycleTemplateSet(vml: vml, source: .bundled)
    }

    /// Strictly extracts VML `<head>` lifecycle templates, `<FontFace>` descriptors,
    /// and `<link rel="stylesheet" href="..."/>` references from a live ``FyreNode`` document root.
    ///
    /// Lifecycle templates are extracted **exclusively** from direct element children of `<head>`
    /// (located at the document root or directly under `<vml>`). Elements carrying `template="..."`
    /// inside `<body>` are never treated as lifecycle templates.
    @MainActor
    public static func extractHead(
        from root: FyreNode,
        baseURL: URL? = nil
    ) -> FyreHeadExtractionResult {
        guard let headNode = findHeadNode(from: root) else {
            return FyreHeadExtractionResult(
                templates: FyreLifecycleTemplateSet(),
                fontFaces: [],
                styleURLs: [],
                hasHeadElement: false
            )
        }

        var extractedTemplates: [FyreLifecycleTemplateKind: FyreLifecycleTemplate] = [:]
        var fontFaces: [FyreFontFaceDescriptor] = []
        var styleURLs: [String] = []

        for child in headNode.children where child.kind == .element {
            switch child.tagName {
            case "FontFace":
                if let descriptor = FontFaceView.descriptor(for: child, baseURL: baseURL) {
                    fontFaces.append(descriptor)
                }
                continue
            case "link":
                let relTokens = (child.attributeValue(for: "rel") ?? "")
                    .lowercased()
                    .split(whereSeparator: \.isWhitespace)
                if relTokens.contains("stylesheet"),
                   !relTokens.contains("alternate"),
                   isCompatibleStylesheetType(child.attributeValue(for: "type")),
                   let rawHref = child.attributeValue(for: "href")?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawHref.isEmpty
                {
                    styleURLs.append(rawHref)
                }
                continue
            default:
                break
            }

            guard let rawKind = child.attributeValue(for: "template")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let kind = FyreLifecycleTemplateKind(rawValue: rawKind)
            else {
                continue
            }

            let presentation = parsePresentation(child.attributeValue(for: "presentation"))

            var renderAttributes = child.attributes
            renderAttributes.removeValue(forKey: "template")
            let renderSubtree = subtreeNode(from: child, rootAttributesOverride: renderAttributes)

            var canonicalAttributes = child.attributes
            canonicalAttributes["template"] = kind.rawValue
            let canonicalSubtree = FyreSubtreeNode(
                id: renderSubtree.id,
                kind: renderSubtree.kind,
                tagName: renderSubtree.tagName,
                textValue: renderSubtree.textValue,
                attributes: canonicalAttributes,
                controlState: renderSubtree.controlState,
                interactionStates: renderSubtree.interactionStates,
                children: renderSubtree.children
            )
            let canonicalVML = LocalVMLSerializer.serialize(canonicalSubtree)

            extractedTemplates[kind] = FyreLifecycleTemplate(
                kind: kind,
                presentation: presentation,
                vml: canonicalVML,
                subtree: renderSubtree,
                source: .liveRemoteHead
            )
        }

        return FyreHeadExtractionResult(
            templates: FyreLifecycleTemplateSet(templates: extractedTemplates),
            fontFaces: fontFaces,
            styleURLs: styleURLs,
            hasHeadElement: true
        )
    }

    func merging(
        _ incoming: FyreLifecycleTemplateSet,
        sourceOverride: FyreLifecycleTemplateSource? = nil
    ) -> FyreLifecycleTemplateSet {
        guard !incoming.isEmpty else { return self }
        var merged = templates
        for (kind, template) in incoming.templates {
            if let sourceOverride {
                merged[kind] = template.withSource(sourceOverride)
            } else {
                merged[kind] = template
            }
        }
        return FyreLifecycleTemplateSet(templates: merged)
    }

    // MARK: - Helpers

    private static func isCompatibleStylesheetType(_ raw: String?) -> Bool {
        guard let raw else { return true }
        let mediaType = raw
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        if mediaType.isEmpty {
            return true
        }
        switch mediaType {
        case "text/swiftui+vss", "application/swiftui+vss", "text/vss", "text/css":
            return true
        default:
            return false
        }
    }

    private static func parsePresentation(_ raw: String?) -> FyreLifecyclePresentation {
        guard let token = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .automatic
        }
        switch token {
        case "overlay":
            return .overlay
        case "replace":
            return .replace
        default:
            return .automatic
        }
    }

    private static func findHeadElement(in topLevelElements: [FyreSubtreeNode]) -> FyreSubtreeNode? {
        if let directHead = topLevelElements.first(where: { $0.tagName == "head" }) {
            return directHead
        }
        if let vmlElement = topLevelElements.first(where: { $0.tagName == "vml" }) {
            return vmlElement.children.first { $0.kind == .element && $0.tagName == "head" }
        }
        return nil
    }

    @MainActor
    private static func findHeadNode(from root: FyreNode) -> FyreNode? {
        if root.kind == .element {
            if root.tagName == "head" {
                return root
            }
            if root.tagName == "vml" {
                return root.children.first { $0.kind == .element && $0.tagName == "head" }
            }
            return nil
        }

        if let directHead = root.children.first(where: { $0.kind == .element && $0.tagName == "head" }) {
            return directHead
        }
        if let vmlNode = root.children.first(where: { $0.kind == .element && $0.tagName == "vml" }) {
            return vmlNode.children.first { $0.kind == .element && $0.tagName == "head" }
        }
        return nil
    }

    /// Iteratively converts a live ``FyreNode`` subtree into an immutable ``FyreSubtreeNode``
    /// without call-stack recursion.
    @MainActor
    private static func subtreeNode(
        from root: FyreNode,
        rootAttributesOverride: [String: String]? = nil
    ) -> FyreSubtreeNode {
        struct Frame {
            let node: FyreNode
            let isRoot: Bool
            var childIndex: Int
            var builtChildren: [FyreSubtreeNode]
        }

        var rootFrame = Frame(node: root, isRoot: true, childIndex: 0, builtChildren: [])
        rootFrame.builtChildren.reserveCapacity(root.children.count)
        var stack: [Frame] = [rootFrame]

        while var frame = stack.popLast() {
            let nodeChildren = frame.node.children
            if frame.childIndex < nodeChildren.count {
                let nextChild = nodeChildren[frame.childIndex]
                frame.childIndex += 1
                stack.append(frame)

                var childFrame = Frame(node: nextChild, isRoot: false, childIndex: 0, builtChildren: [])
                childFrame.builtChildren.reserveCapacity(nextChild.children.count)
                stack.append(childFrame)
            } else {
                let attrs = (frame.isRoot ? rootAttributesOverride : nil) ?? frame.node.attributes
                let built = FyreSubtreeNode(
                    id: frame.node.id,
                    kind: frame.node.kind,
                    tagName: frame.node.tagName,
                    textValue: frame.node.textValue,
                    attributes: attrs,
                    controlState: frame.node.controlState,
                    interactionStates: frame.node.interactionStates,
                    children: frame.builtChildren
                )
                if stack.isEmpty {
                    return built
                }
                stack[stack.count - 1].builtChildren.append(built)
            }
        }

        return FyreSubtreeNode(
            id: root.id,
            kind: root.kind,
            tagName: root.tagName,
            textValue: root.textValue,
            attributes: rootAttributesOverride ?? root.attributes,
            controlState: root.controlState,
            interactionStates: root.interactionStates,
            children: []
        )
    }
}

// MARK: - Per-Origin 4-Tier Lifecycle Template Store & Disk Cache

/// Manages VML §3.3 `<head>` lifecycle templates with a deterministic 4-tier cascade
/// (live remote `<head>` -> disk-cached remote `<head>` -> bundled templates -> built-in fallback)
/// and bounded, atomic, off-main-actor per-origin persistence.
@Observable
@MainActor
public final class FyreLifecycleTemplateStore {
    /// Current on-disk cache JSON schema version.
    public nonisolated static let cacheSchemaVersion: Int = 1

    /// Maximum allowed on-disk JSON file size per origin (128 KB).
    public nonisolated static let maxOriginCacheBytes: Int = 128 * 1024

    /// Maximum number of per-origin cache files retained on disk.
    public nonisolated static let maxCachedOrigins: Int = 32

    private nonisolated static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    private struct PersistedOriginTemplates: Codable, Sendable {
        let schemaVersion: Int
        let origin: String
        let updatedAt: Date
        let templates: [String: String]

        enum CodingKeys: String, CodingKey {
            case schemaVersion
            case origin
            case updatedAt
            case templates
        }

        init(
            schemaVersion: Int = FyreLifecycleTemplateStore.cacheSchemaVersion,
            origin: String,
            updatedAt: Date = Date(),
            templates: [String: String]
        ) {
            self.schemaVersion = schemaVersion
            self.origin = origin
            self.updatedAt = updatedAt
            self.templates = templates
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
            self.origin = try container.decode(String.self, forKey: .origin)
            if let numericDate = try? container.decode(Double.self, forKey: .updatedAt) {
                guard numericDate.isFinite else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .updatedAt,
                        in: container,
                        debugDescription: "Non-finite updatedAt timestamp."
                    )
                }
                self.updatedAt = Date(timeIntervalSinceReferenceDate: numericDate)
            } else if let isoString = try? container.decode(String.self, forKey: .updatedAt),
                      let parsed = ISO8601DateFormatter().date(from: isoString)
            {
                self.updatedAt = parsed
            } else {
                self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
            }
            self.templates = try container.decode([String: String].self, forKey: .templates)
        }
    }

    /// Monotonically incremented whenever live, preloaded, bundled, or cleared template state changes.
    public private(set) var revision: UInt64 = 0

    /// Bundled fallback templates provided by the host application.
    public private(set) var bundledTemplates: FyreLifecycleTemplateSet

    /// Directory holding per-origin SHA-256 JSON cache files, or `nil` for memory-only storage.
    public let cacheDirectory: URL?

    @ObservationIgnored
    private var liveByOrigin: [String: FyreLifecycleTemplateSet] = [:]

    @ObservationIgnored
    private var diskCachedByOrigin: [String: FyreLifecycleTemplateSet] = [:]

    @ObservationIgnored
    private var diskLoadedOrigins: Set<String> = []

    @ObservationIgnored
    private var pendingClearAllCount: Int = 0

    @ObservationIgnored
    private var persistenceTask: Task<Void, Never>?

    /// Default cache directory (`Library/Caches/dev.fyre.crane.lifecycle/`).
    public static func defaultCacheDirectory() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("dev.fyre.crane.lifecycle", isDirectory: true)
    }

    /// Computes a normalized origin key `"<scheme>://<host>[:<port>]"` for `url`.
    ///
    /// Lowercases scheme and host, omits default ports (`80` for `http`, `443` for `https`),
    /// and returns `nil` when `url` is `nil` or lacks a scheme or host.
    public static func originKey(for url: URL?) -> String? {
        guard let url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let rawScheme = components.scheme?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !rawScheme.isEmpty,
              let rawHost = components.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !rawHost.isEmpty
        else {
            return nil
        }

        let formattedHost: String
        if rawHost.contains(":"), !rawHost.hasPrefix("[") {
            formattedHost = "[\(rawHost)]"
        } else {
            formattedHost = rawHost
        }

        if let port = components.port {
            let isDefaultPort = (rawScheme == "http" && port == 80) || (rawScheme == "https" && port == 443)
            if !isDefaultPort {
                return "\(rawScheme)://\(formattedHost):\(port)"
            }
        }
        return "\(rawScheme)://\(formattedHost)"
    }

    public init(
        bundledTemplates: FyreLifecycleTemplateSet = FyreLifecycleTemplateSet(),
        cacheDirectory: URL? = FyreLifecycleTemplateStore.defaultCacheDirectory()
    ) {
        self.bundledTemplates = bundledTemplates
        self.cacheDirectory = cacheDirectory
    }

    /// Replaces the bundled template fallback set and notifies SwiftUI observers.
    public func setBundledTemplates(_ templates: FyreLifecycleTemplateSet) {
        bundledTemplates = templates
        revision &+= 1
    }

    /// Merges newly extracted remote `<head>` lifecycle templates for `origin`, marks them
    /// ``FyreLifecycleTemplateSource/liveRemoteHead``, and persists them atomically off-main-actor.
    ///
    /// Empty template sets are ignored so pages without `<head>` lifecycle templates never
    /// wipe previously cached templates for that origin.
    public func updateRemoteTemplates(_ templates: FyreLifecycleTemplateSet, forOrigin origin: String) {
        guard !templates.isEmpty else { return }
        let normalizedOrigin = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedOrigin.isEmpty else { return }

        let existing = liveByOrigin[normalizedOrigin] ?? FyreLifecycleTemplateSet()
        let merged = existing.merging(templates, sourceOverride: .liveRemoteHead)
        liveByOrigin[normalizedOrigin] = merged
        revision &+= 1

        guard let cacheDirectory else { return }

        var incomingVMLByKind: [String: String] = [:]
        incomingVMLByKind.reserveCapacity(merged.templates.count)
        for (kind, template) in merged.templates {
            incomingVMLByKind[kind.rawValue] = template.vml
        }

        let snapshotVMLByKind = incomingVMLByKind
        enqueuePersistence {
            Self.persistOriginTemplates(
                origin: normalizedOrigin,
                incomingVMLByKind: snapshotVMLByKind,
                in: cacheDirectory
            )
        }
    }

    /// Preloads on-disk cached `<head>` templates for `origin` into memory if not already loaded.
    ///
    /// Validates file size (`<= 128 KB`), `schemaVersion == 1`, origin match, and well-formed VML,
    /// cleanly logging and ignoring corrupt or oversized files without crashing.
    public func preloadOrigin(_ origin: String) {
        let normalizedOrigin = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedOrigin.isEmpty else { return }
        guard !diskLoadedOrigins.contains(normalizedOrigin) else { return }
        let loaded = loadDiskCachedIfNeeded(forOrigin: normalizedOrigin)
        if !loaded.isEmpty {
            revision &+= 1
        }
    }

    /// Awaits completion of all queued off-main-actor disk persistence operations.
    public func flushPersistence() async {
        while let pending = persistenceTask {
            await pending.value
            if persistenceTask == pending {
                persistenceTask = nil
            }
        }
    }

    /// Resolves the highest-priority lifecycle template for `kind` and `origin`:
    /// 1. Live remote `<head>` for `origin` (`.liveRemoteHead`)
    /// 2. Disk-cached remote `<head>` for `origin` (`.cachedRemoteHead`)
    /// 3. Bundled templates (`.bundled`)
    /// 4. `nil` (built-in minimal SwiftUI fallback)
    public func template(
        for kind: FyreLifecycleTemplateKind,
        origin: String?
    ) -> FyreLifecycleTemplate? {
        // Subscribe SwiftUI observers to store mutations without mutating state during body evaluation.
        _ = revision

        if let rawOrigin = origin?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawOrigin.isEmpty
        {
            if let live = liveByOrigin[rawOrigin]?[kind] {
                return live
            }
            if let cached = loadDiskCachedIfNeeded(forOrigin: rawOrigin)[kind] {
                return cached
            }
        }

        return bundledTemplates[kind]
    }

    /// Clears live and disk-cached templates for `origin` and removes its cache file from disk.
    public func clearCachedTemplates(forOrigin origin: String) {
        let normalizedOrigin = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedOrigin.isEmpty else { return }

        liveByOrigin.removeValue(forKey: normalizedOrigin)
        diskCachedByOrigin.removeValue(forKey: normalizedOrigin)
        // Keep marked as loaded so lookups before async file removal finishes never resurrect stale data.
        diskLoadedOrigins.insert(normalizedOrigin)
        revision &+= 1

        guard let cacheDirectory else { return }
        enqueuePersistence {
            Self.deleteOriginCacheFile(origin: normalizedOrigin, in: cacheDirectory)
        }
    }

    /// Clears all live and disk-cached templates across all origins and removes all cache files.
    public func clearAllCachedTemplates() {
        liveByOrigin.removeAll()
        diskCachedByOrigin.removeAll()
        diskLoadedOrigins.removeAll()
        revision &+= 1

        guard let cacheDirectory else { return }
        pendingClearAllCount += 1
        enqueuePersistence { [weak self] in
            Self.deleteAllCacheFiles(in: cacheDirectory)
            await MainActor.run {
                guard let self else { return }
                self.pendingClearAllCount = max(0, self.pendingClearAllCount - 1)
            }
        }
    }

    // MARK: - Internal Disk Load & Serialized Off-Main-Actor Persistence

    private func loadDiskCachedIfNeeded(forOrigin origin: String) -> FyreLifecycleTemplateSet {
        if let cached = diskCachedByOrigin[origin] {
            return cached
        }
        if diskLoadedOrigins.contains(origin) || pendingClearAllCount > 0 {
            return FyreLifecycleTemplateSet()
        }

        diskLoadedOrigins.insert(origin)
        guard let cacheDirectory else {
            return FyreLifecycleTemplateSet()
        }

        let loaded = Self.readValidatedOriginTemplates(origin: origin, in: cacheDirectory)
        if !loaded.isEmpty {
            diskCachedByOrigin[origin] = loaded
        }
        return loaded
    }

    private func enqueuePersistence(_ work: @escaping @Sendable () async -> Void) {
        let previous = persistenceTask
        let next = Task.detached(priority: .utility) {
            await previous?.value
            await work()
        }
        persistenceTask = next
    }

    nonisolated static func cacheFileURL(forOrigin origin: String, in directory: URL) -> URL {
        directory.appendingPathComponent("\(sha256Hex(origin)).json", isDirectory: false)
    }

    private nonisolated static func sha256Hex(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private nonisolated static func readValidatedOriginTemplates(
        origin: String,
        in directory: URL
    ) -> FyreLifecycleTemplateSet {
        let fileURL = cacheFileURL(forOrigin: origin, in: directory)
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            return FyreLifecycleTemplateSet()
        }

        do {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else {
                FyreLoggers.engine.warning(
                    "Ignoring non-regular lifecycle cache entry at \(fileURL.lastPathComponent, privacy: .public)"
                )
                return FyreLifecycleTemplateSet()
            }
            if let fileSize = values.fileSize, fileSize > maxOriginCacheBytes {
                FyreLoggers.engine.warning(
                    "Ignoring oversized lifecycle cache file (\(fileSize, privacy: .public) bytes > \(maxOriginCacheBytes, privacy: .public)) for origin \(origin, privacy: .public)"
                )
                return FyreLifecycleTemplateSet()
            }

            let data = try Data(contentsOf: fileURL)
            guard data.count <= maxOriginCacheBytes else {
                FyreLoggers.engine.warning(
                    "Ignoring oversized lifecycle cache payload (\(data.count, privacy: .public) bytes) for origin \(origin, privacy: .public)"
                )
                return FyreLifecycleTemplateSet()
            }

            let decoded = try JSONDecoder().decode(PersistedOriginTemplates.self, from: data)
            guard decoded.schemaVersion == cacheSchemaVersion else {
                FyreLoggers.engine.warning(
                    "Ignoring lifecycle cache file with unsupported schemaVersion \(decoded.schemaVersion, privacy: .public) for origin \(origin, privacy: .public)"
                )
                return FyreLifecycleTemplateSet()
            }
            guard decoded.origin == origin else {
                FyreLoggers.engine.warning(
                    "Ignoring lifecycle cache file with mismatched origin for \(origin, privacy: .public)"
                )
                return FyreLifecycleTemplateSet()
            }

            var parsedTemplates: [FyreLifecycleTemplateKind: FyreLifecycleTemplate] = [:]
            for (kindRaw, vml) in decoded.templates {
                guard let kind = FyreLifecycleTemplateKind(rawValue: kindRaw) else {
                    FyreLoggers.engine.warning(
                        "Ignoring unknown cached lifecycle template kind '\(kindRaw, privacy: .public)' for origin \(origin, privacy: .public)"
                    )
                    continue
                }
                do {
                    let parsedSet = try FyreLifecycleTemplateSet(vml: vml, source: .cachedRemoteHead)
                    if let matched = parsedSet[kind] {
                        parsedTemplates[kind] = matched
                    } else {
                        FyreLoggers.engine.warning(
                            "Cached lifecycle template VML did not declare expected kind '\(kindRaw, privacy: .public)' for origin \(origin, privacy: .public)"
                        )
                    }
                } catch {
                    FyreLoggers.engine.warning(
                        "Ignoring corrupt cached lifecycle VML for '\(kindRaw, privacy: .public)' (\(origin, privacy: .public)): \(error.localizedDescription, privacy: .public)"
                    )
                }
            }

            return FyreLifecycleTemplateSet(templates: parsedTemplates)
        } catch {
            FyreLoggers.engine.warning(
                "Ignoring unreadable lifecycle cache file for origin \(origin, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return FyreLifecycleTemplateSet()
        }
    }

    private nonisolated static func persistOriginTemplates(
        origin: String,
        incomingVMLByKind: [String: String],
        in directory: URL
    ) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            FyreLoggers.engine.warning(
                "Failed to create lifecycle template cache directory: \(error.localizedDescription, privacy: .public)"
            )
            return
        }

        let fileURL = cacheFileURL(forOrigin: origin, in: directory)

        // Preserve previously persisted kinds for this origin that were not overwritten by this page.
        var mergedVMLByKind: [String: String] = [:]
        let existingOnDisk = readValidatedOriginTemplates(origin: origin, in: directory)
        for (kind, template) in existingOnDisk.templates {
            mergedVMLByKind[kind.rawValue] = template.vml
        }
        for (kindRaw, vml) in incomingVMLByKind {
            mergedVMLByKind[kindRaw] = vml
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        let now = Date()
        var encodedData: Data?
        if let merged = try? encoder.encode(
            PersistedOriginTemplates(origin: origin, updatedAt: now, templates: mergedVMLByKind)
        ), merged.count <= maxOriginCacheBytes {
            encodedData = merged
        } else if let incomingOnly = try? encoder.encode(
            PersistedOriginTemplates(origin: origin, updatedAt: now, templates: incomingVMLByKind)
        ), incomingOnly.count <= maxOriginCacheBytes {
            encodedData = incomingOnly
        } else {
            FyreLoggers.engine.warning(
                "Skipped persisting lifecycle templates for origin \(origin, privacy: .public): payload exceeds \(maxOriginCacheBytes, privacy: .public) byte limit"
            )
            return
        }

        guard let dataToWrite = encodedData else { return }

        do {
            try dataToWrite.write(to: fileURL, options: [.atomic])
        } catch {
            FyreLoggers.engine.warning(
                "Failed to persist lifecycle template cache for origin \(origin, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return
        }

        pruneCacheDirectory(directory, keeping: fileURL)
    }

    private nonisolated static func pruneCacheDirectory(_ directory: URL, keeping keptFileURL: URL) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let keptStandardized = keptFileURL.standardizedFileURL
        var cacheFiles: [(url: URL, modifiedAt: Date)] = []
        cacheFiles.reserveCapacity(entries.count)

        for url in entries where url.pathExtension.lowercased() == "json" {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard values?.isRegularFile == true else { continue }
            cacheFiles.append((url: url, modifiedAt: values?.contentModificationDate ?? .distantPast))
        }

        guard cacheFiles.count > maxCachedOrigins else { return }

        cacheFiles.sort { lhs, rhs in
            let lhsIsKept = lhs.url.standardizedFileURL == keptStandardized
            let rhsIsKept = rhs.url.standardizedFileURL == keptStandardized
            if lhsIsKept != rhsIsKept {
                return lhsIsKept
            }
            if lhs.modifiedAt != rhs.modifiedAt {
                return lhs.modifiedAt > rhs.modifiedAt
            }
            return lhs.url.lastPathComponent < rhs.url.lastPathComponent
        }

        for excess in cacheFiles.dropFirst(maxCachedOrigins) {
            try? fm.removeItem(at: excess.url)
        }
    }

    private nonisolated static func deleteOriginCacheFile(origin: String, in directory: URL) {
        let fileURL = cacheFileURL(forOrigin: origin, in: directory)
        try? FileManager.default.removeItem(at: fileURL)
    }

    private nonisolated static func deleteAllCacheFiles(in directory: URL) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for url in entries where url.pathExtension.lowercased() == "json" {
            try? fm.removeItem(at: url)
        }
    }
}

// MARK: - Render Context, Environment & Isolated Lifecycle Template View

/// Live contextual metadata injected into a rendered VML §3.3 `<head>` lifecycle template.
public struct FyreLifecycleRenderContext: Sendable, Equatable {
    public let errorMessage: String?
    public let statusCode: Int?
    public let url: URL?

    public init(
        errorMessage: String? = nil,
        statusCode: Int? = nil,
        url: URL? = nil
    ) {
        self.errorMessage = errorMessage
        self.statusCode = statusCode
        self.url = url
    }
}

private struct FyreLifecycleActionHandlerKey: EnvironmentKey {
    static let defaultValue: (@MainActor (FyreLifecycleLocalAction) -> Void)? = nil
}

extension EnvironmentValues {
    /// Local action handler invoked by `<Button action="retry|reload|back">` inside
    /// a rendered ``FyreLifecycleTemplateView``.
    public var fyreLifecycleActionHandler: (@MainActor (FyreLifecycleLocalAction) -> Void)? {
        get { self[FyreLifecycleActionHandlerKey.self] }
        set { self[FyreLifecycleActionHandlerKey.self] = newValue }
    }
}

/// Renders a VML §3.3 `<head>` lifecycle template inside an isolated ``FyreNodeStore``
/// without mutating or polluting the active tab session's live DOM tree or geometry snapshot.
@MainActor
public struct FyreLifecycleTemplateView: View {
    /// Non-observable cache box that owns the isolated ``FyreNodeStore`` and rebuilds it
    /// strictly when `template` or `context` changes, avoiding allocations on repeated `body` passes
    /// and guaranteeing an immediately materialized root on Frame 0.
    @MainActor
    private final class TemplateMaterializer {
        private let store = FyreNodeStore(geometry: nil)
        private var cachedTemplate: FyreLifecycleTemplate?
        private var cachedContext: FyreLifecycleRenderContext?
        private var commitSequence: UInt64 = 0

        func rootNode(
            for template: FyreLifecycleTemplate,
            context: FyreLifecycleRenderContext
        ) -> FyreNode? {
            if let existingRoot = store.root,
               cachedTemplate == template,
               cachedContext == context
            {
                return existingRoot
            }

            let contextualSubtree = FyreLifecycleTemplateView.contextualSubtree(
                for: template,
                context: context
            )
            commitSequence &+= 1
            if commitSequence == 0 {
                commitSequence = 1
            }
            _ = store.apply(
                RenderCommit(
                    tabID: 0,
                    sequence: commitSequence,
                    ops: [.resetDocument(root: contextualSubtree)]
                )
            )
            cachedTemplate = template
            cachedContext = context
            return store.root
        }
    }

    public let template: FyreLifecycleTemplate
    public let engine: FyreEngine
    public let session: FyreTabSession?
    public let hasRenderedBody: Bool
    public let context: FyreLifecycleRenderContext
    public let onAction: @MainActor (FyreLifecycleLocalAction) -> Void

    @State private var materializer = TemplateMaterializer()

    public init(
        template: FyreLifecycleTemplate,
        engine: FyreEngine,
        session: FyreTabSession? = nil,
        hasRenderedBody: Bool,
        context: FyreLifecycleRenderContext = FyreLifecycleRenderContext(),
        onAction: @escaping @MainActor (FyreLifecycleLocalAction) -> Void
    ) {
        self.template = template
        self.engine = engine
        self.session = session
        self.hasRenderedBody = hasRenderedBody
        self.context = context
        self.onAction = onAction
    }

    public var body: some View {
        let isFullScreen = !hasRenderedBody || template.presentation == .replace
        if let root = materializer.rootNode(for: template, context: context) {
            if isFullScreen {
                applyEnvironment(
                    NodeView(node: root)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                )
            } else {
                applyEnvironment(
                    SwiftUI.VStack(spacing: 0) {
                        NodeView(node: root)
                            .padding(.horizontal, 14)
                            .padding(.top, 10)
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                )
            }
        }
    }

    @ViewBuilder
    private func applyEnvironment<Content: View>(_ content: Content) -> some View {
        let base = content
            .environment(engine)
            .environment(engine.modifierParser)
            .environment(
                \.fyreContext,
                FyreRenderContext(
                    session: session,
                    engine: engine,
                    modifierParser: engine.modifierParser
                )
            )
            .environment(\.fyreLifecycleActionHandler, onAction)
        if let session {
            base.environment(session)
        } else {
            base
        }
    }

    /// Iteratively clones `template.subtree` with fresh unique node IDs, injecting
    /// `errorMessage`, `statusCode`, and `failedURL` on the root node and replacing text children
    /// of any `<Text context="errorMessage|statusCode|failedURL">` node when the corresponding
    /// live context value is non-nil (preserving fallback children when `nil`).
    static func contextualSubtree(
        for template: FyreLifecycleTemplate,
        context: FyreLifecycleRenderContext
    ) -> FyreSubtreeNode {
        struct Frame {
            let node: FyreSubtreeNode
            let isRoot: Bool
            let assignedID: FyreNodeID
            let overrideText: String?
            var childIndex: Int
            var builtChildren: [FyreSubtreeNode]
        }

        var nextID: FyreNodeID = 1
        func allocateID() -> FyreNodeID {
            let id = nextID
            nextID &+= 1
            if nextID == 0 { nextID = 1 }
            return id
        }

        func resolvedContextText(for node: FyreSubtreeNode) -> String? {
            guard node.kind == .element, node.tagName == "Text" else {
                return nil
            }
            guard let key = node.attributes["context"]?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return nil
            }
            switch key {
            case "errorMessage":
                return context.errorMessage
            case "statusCode":
                return context.statusCode.map(String.init)
            case "failedURL":
                return context.url?.absoluteString
            default:
                return nil
            }
        }

        func attributesForNode(_ node: FyreSubtreeNode, isRoot: Bool, stripTextContentAttrs: Bool) -> [String: String] {
            var attrs = node.attributes
            if isRoot {
                attrs.removeValue(forKey: "template")
                if let errorMessage = context.errorMessage {
                    attrs["errorMessage"] = errorMessage
                }
                if let statusCode = context.statusCode {
                    attrs["statusCode"] = String(statusCode)
                }
                if let url = context.url {
                    attrs["failedURL"] = url.absoluteString
                }
            }
            if stripTextContentAttrs {
                attrs.removeValue(forKey: "content")
                attrs.removeValue(forKey: "verbatim")
            }
            return attrs
        }

        let source = template.subtree
        let rootOverride = resolvedContextText(for: source)
        var rootFrame = Frame(
            node: source,
            isRoot: true,
            assignedID: allocateID(),
            overrideText: rootOverride,
            childIndex: 0,
            builtChildren: []
        )
        if rootOverride == nil {
            rootFrame.builtChildren.reserveCapacity(source.children.count)
        }

        var stack: [Frame] = [rootFrame]
        while var frame = stack.popLast() {
            if let liveText = frame.overrideText {
                let textChild = FyreSubtreeNode(
                    id: allocateID(),
                    kind: .text,
                    textValue: liveText
                )
                let built = FyreSubtreeNode(
                    id: frame.assignedID,
                    kind: frame.node.kind,
                    tagName: frame.node.tagName,
                    textValue: frame.node.textValue,
                    attributes: attributesForNode(
                        frame.node,
                        isRoot: frame.isRoot,
                        stripTextContentAttrs: true
                    ),
                    controlState: frame.node.controlState,
                    interactionStates: frame.node.interactionStates,
                    children: [textChild]
                )
                if stack.isEmpty {
                    return built
                }
                stack[stack.count - 1].builtChildren.append(built)
                continue
            }

            let sourceChildren = frame.node.children
            if frame.childIndex < sourceChildren.count {
                let child = sourceChildren[frame.childIndex]
                frame.childIndex += 1
                stack.append(frame)

                let childOverride = resolvedContextText(for: child)
                var childFrame = Frame(
                    node: child,
                    isRoot: false,
                    assignedID: allocateID(),
                    overrideText: childOverride,
                    childIndex: 0,
                    builtChildren: []
                )
                if childOverride == nil {
                    childFrame.builtChildren.reserveCapacity(child.children.count)
                }
                stack.append(childFrame)
            } else {
                let built = FyreSubtreeNode(
                    id: frame.assignedID,
                    kind: frame.node.kind,
                    tagName: frame.node.tagName,
                    textValue: frame.node.textValue,
                    attributes: attributesForNode(
                        frame.node,
                        isRoot: frame.isRoot,
                        stripTextContentAttrs: false
                    ),
                    controlState: frame.node.controlState,
                    interactionStates: frame.node.interactionStates,
                    children: frame.builtChildren
                )
                if stack.isEmpty {
                    return built
                }
                stack[stack.count - 1].builtChildren.append(built)
            }
        }

        return source
    }
}
