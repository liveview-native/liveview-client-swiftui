//
//  ShareLink.swift
//  FyreSwiftUI
//

import SwiftUI
import CoreTransferable
import FyreBridge

/// Opens a system share sheet when tapped.
///
/// ## Attributes
/// * `item` - A single URL or string to share.
/// * `items` - A JSON-encoded array (or comma-separated list) of strings to share.
/// * `subject` - Optional subject text.
/// * `message` - Optional message text.
struct ShareLink: View {
    let node: FyreNode

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var subject: String? {
        node.attributeValue(for: "subject")
    }

    private var message: String? {
        node.attributeValue(for: "message")
    }

    private var item: String? {
        node.attributeValue(for: "item")
    }

    private var items: [String]? {
        guard let raw = node.attributeValue(for: "items") else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let rawList: [String]
        if let data = trimmed.data(using: .utf8),
           let decoded = try? FyreControlHelpers.jsonDecoder.decode([String].self, from: data) {
            rawList = decoded
        } else {
            rawList = trimmed
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return rawList.filter { candidate in
            if Self.hasDisallowedURLScheme(candidate) {
                FyreDiagnostics.emit(
                    severity: .warning,
                    category: .attribute,
                    code: "FYRE-ATTR-001",
                    message: "Rejected disallowed URL scheme in <ShareLink> items entry \"\(candidate)\".",
                    hint: "Use http, https, mailto, tel URLs or plain text in <ShareLink>.",
                    node: node,
                    session: activeSession,
                    dedupeKey: "sharelink-disallowed:\(node.id):\(candidate)",
                    deferSessionRecord: true
                )
                return false
            }
            return true
        }
    }

    private func bucketChildren() -> (labels: [FyreNode], previews: [FyreNode]) {
        var labels: [FyreNode] = []
        var previews: [FyreNode] = []
        for child in node.children {
            if child.kind == .element && child.tagName == "SharePreview" {
                previews.append(child)
                continue
            }
            let template = child.templateName
            guard template == nil || template == "label" else { continue }
            guard child.isRenderableInContainer else { continue }
            labels.append(child)
        }
        return (labels, previews)
    }

    var body: some View {
        #if !os(tvOS)
        let buckets = bucketChildren()
        let useDefaultLabel = buckets.labels.isEmpty
        let subjectText = subject.map(SwiftUI.Text.init)
        let messageText = message.map(SwiftUI.Text.init)

        SwiftUI.Group {
            if let items, !items.isEmpty {
                let previews = Self.resolvePreviews(
                    for: items,
                    in: node,
                    previewNodes: buckets.previews,
                    modifierParser: activeModifierParser,
                    session: activeSession
                )
                if useDefaultLabel {
                    switch previews {
                    case nil:
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        )
                    case let .titled(titles):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(titles.value(for: shareItem))
                        }
                    case let .complete(titles, images, icons):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(
                                titles.value(for: shareItem),
                                image: images.value(for: shareItem),
                                icon: icons.value(for: shareItem)
                            )
                        }
                    case let .imageOnly(titles, images):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(
                                titles.value(for: shareItem),
                                image: images.value(for: shareItem)
                            )
                        }
                    case let .iconOnly(titles, icons):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(
                                titles.value(for: shareItem),
                                icon: icons.value(for: shareItem)
                            )
                        }
                    }
                } else {
                    switch previews {
                    case nil:
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) {
                            labelView(buckets.labels)
                        }
                    case let .titled(titles):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(titles.value(for: shareItem))
                        } label: {
                            labelView(buckets.labels)
                        }
                    case let .complete(titles, images, icons):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(
                                titles.value(for: shareItem),
                                image: images.value(for: shareItem),
                                icon: icons.value(for: shareItem)
                            )
                        } label: {
                            labelView(buckets.labels)
                        }
                    case let .imageOnly(titles, images):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(
                                titles.value(for: shareItem),
                                image: images.value(for: shareItem)
                            )
                        } label: {
                            labelView(buckets.labels)
                        }
                    case let .iconOnly(titles, icons):
                        SwiftUI.ShareLink(
                            items: items,
                            subject: subjectText,
                            message: messageText
                        ) { shareItem in
                            SharePreview(
                                titles.value(for: shareItem),
                                icon: icons.value(for: shareItem)
                            )
                        } label: {
                            labelView(buckets.labels)
                        }
                    }
                }
            } else if let item, !item.isEmpty {
                if Self.hasDisallowedURLScheme(item) {
                    let _ = node.safeShareURL(for: "item", session: activeSession)
                    if !useDefaultLabel {
                        labelView(buckets.labels)
                    }
                } else {
                    let previewBranch = Self.resolvePreviews(
                        for: [item],
                        in: node,
                        previewNodes: buckets.previews,
                        modifierParser: activeModifierParser,
                        session: activeSession
                    )
                    if let shareURL = Self.parsedShareURL(from: item) {
                        if let previewBranch {
                            singleItemShareLinkWithPreview(
                                item: shareURL,
                                previewKey: item,
                                previewBranch: previewBranch,
                                labelNodes: buckets.labels,
                                subject: subjectText,
                                message: messageText
                            )
                        } else if useDefaultLabel {
                            SwiftUI.ShareLink(
                                item: shareURL,
                                subject: subjectText,
                                message: messageText
                            )
                        } else {
                            SwiftUI.ShareLink(
                                item: shareURL,
                                subject: subjectText,
                                message: messageText
                            ) {
                                labelView(buckets.labels)
                            }
                        }
                    } else {
                        if let previewBranch {
                            singleItemShareLinkWithPreview(
                                item: item,
                                previewKey: item,
                                previewBranch: previewBranch,
                                labelNodes: buckets.labels,
                                subject: subjectText,
                                message: messageText
                            )
                        } else if useDefaultLabel {
                            SwiftUI.ShareLink(
                                item: item,
                                subject: subjectText,
                                message: messageText
                            )
                        } else {
                            SwiftUI.ShareLink(
                                item: item,
                                subject: subjectText,
                                message: messageText
                            ) {
                                labelView(buckets.labels)
                            }
                        }
                    }
                }
            }
        }
        #else
        EmptyView()
        #endif
    }

    #if !os(tvOS)
    @ViewBuilder
    private func singleItemShareLinkWithPreview<T: Transferable>(
        item: T,
        previewKey: String,
        previewBranch: PreviewBranch<String>,
        labelNodes: [FyreNode],
        subject: SwiftUI.Text?,
        message: SwiftUI.Text?
    ) -> some View {
        if labelNodes.isEmpty {
            switch previewBranch {
            case let .titled(titles):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(titles.value(for: previewKey))
                )
            case let .complete(titles, images, icons):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(
                        titles.value(for: previewKey),
                        image: images.value(for: previewKey),
                        icon: icons.value(for: previewKey)
                    )
                )
            case let .imageOnly(titles, images):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(
                        titles.value(for: previewKey),
                        image: images.value(for: previewKey)
                    )
                )
            case let .iconOnly(titles, icons):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(
                        titles.value(for: previewKey),
                        icon: icons.value(for: previewKey)
                    )
                )
            }
        } else {
            switch previewBranch {
            case let .titled(titles):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(titles.value(for: previewKey))
                ) {
                    labelView(labelNodes)
                }
            case let .complete(titles, images, icons):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(
                        titles.value(for: previewKey),
                        image: images.value(for: previewKey),
                        icon: icons.value(for: previewKey)
                    )
                ) {
                    labelView(labelNodes)
                }
            case let .imageOnly(titles, images):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(
                        titles.value(for: previewKey),
                        image: images.value(for: previewKey)
                    )
                ) {
                    labelView(labelNodes)
                }
            case let .iconOnly(titles, icons):
                SwiftUI.ShareLink(
                    item: item,
                    subject: subject,
                    message: message,
                    preview: SharePreview(
                        titles.value(for: previewKey),
                        icon: icons.value(for: previewKey)
                    )
                ) {
                    labelView(labelNodes)
                }
            }
        }
    }
    #endif

    private static let disallowedShareSchemes: Set<String> = [
        "file", "javascript", "data", "blob", "vbscript",
    ]

    static func hasDisallowedURLScheme(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.firstIndex(of: ":") else { return false }
        let scheme = trimmed[..<colon].lowercased()
        return disallowedShareSchemes.contains(scheme)
    }

    static func parsedShareURL(from raw: String) -> URL? {
        FyreNode.sanitizedURL(
            from: raw,
            relativeTo: nil,
            allowedSchemes: FyreNode.shareLinkAllowedURLSchemes
        )
    }

    @ViewBuilder
    private func labelView(_ nodes: [FyreNode]) -> some View {
        ForEach(FyreNode.disambiguatedChildren(nodes)) { item in
            NodeView(node: item.node)
        }
        .environment(\.fyreStackAxis, nil)
    }

    enum PreviewBranch<Item: Hashable> {
        struct Properties<Property> {
            let values: [Item: Property]
            let fallback: Property

            init(_ values: [Item: Property], fallback: Property) {
                self.values = values
                self.fallback = fallback
            }

            func value(for item: Item?) -> Property {
                guard let item, let value = values[item] else {
                    return fallback
                }
                return value
            }
        }

        case titled(Properties<String>)
        case imageOnly(Properties<String>, Properties<SwiftUI.Image>)
        case iconOnly(Properties<String>, Properties<SwiftUI.Image>)
        case complete(Properties<String>, images: Properties<SwiftUI.Image>, icons: Properties<SwiftUI.Image>)
    }

    private struct PreviewData {
        let title: String
        let image: SwiftUI.Image?
        let icon: SwiftUI.Image?
    }

    @MainActor
    static func resolvePreviews(
        for items: [String],
        in node: FyreNode,
        previewNodes: [FyreNode]? = nil,
        modifierParser parser: ModifierParser? = nil,
        session: FyreTabSession? = nil
    ) -> PreviewBranch<String>? {
        let sharePreviews = previewNodes ?? node.children.filter {
            $0.kind == .element && $0.tagName == "SharePreview"
        }

        var previews: ([String: PreviewData], default: PreviewData?) = sharePreviews
            .reduce(into: ([:], default: nil)) { pairs, element in
                let title = element.attributeValue(for: "title") ?? ""
                let image = element.children
                    .first {
                        $0.kind == .element
                            && $0.tagName == "Image"
                            && $0.templateName == "image"
                    }
                    .flatMap { ImageView(node: $0).imageContent(using: parser, session: session) }
                let icon = element.children
                    .first {
                        $0.kind == .element
                            && $0.tagName == "Image"
                            && $0.templateName == "icon"
                    }
                    .flatMap { ImageView(node: $0).imageContent(using: parser, session: session) }

                let data = PreviewData(title: title, image: image, icon: icon)
                if let itemKey = element.attributeValue(for: "item") {
                    pairs.0[itemKey] = data
                } else {
                    pairs.1 = data
                }
            }

        guard !previews.0.isEmpty || previews.1 != nil else { return nil }

        let itemSet = Set(items)
        if previews.default == nil && !itemSet.isSubset(of: previews.0.keys) {
            previews.default = PreviewData(title: "", image: nil, icon: nil)
        }

        let effectivePreviews: [PreviewData] = items.compactMap { previews.0[$0] ?? previews.default }
        let hasAllImages = !effectivePreviews.isEmpty && effectivePreviews.allSatisfy { $0.image != nil }
        let hasAllIcons = !effectivePreviews.isEmpty && effectivePreviews.allSatisfy { $0.icon != nil }

        let referencedEntries = previews.0.filter { itemSet.contains($0.key) }
        let titleFallback = previews.default?.title ?? referencedEntries.values.first?.title ?? previews.0.values.first?.title ?? ""
        let titles = PreviewBranch<String>.Properties(
            referencedEntries.mapValues(\.title),
            fallback: titleFallback
        )

        let imageValues = referencedEntries.compactMapValues(\.image)
        let iconValues = referencedEntries.compactMapValues(\.icon)
        let fallbackImage = previews.default?.image ?? imageValues.values.first
        let fallbackIcon = previews.default?.icon ?? iconValues.values.first

        switch (hasAllImages, hasAllIcons) {
        case (true, false):
            if let fallbackImage {
                return .imageOnly(titles, .init(imageValues, fallback: fallbackImage))
            }
            return .titled(titles)
        case (false, true):
            if let fallbackIcon {
                return .iconOnly(titles, .init(iconValues, fallback: fallbackIcon))
            }
            return .titled(titles)
        case (true, true):
            if let fallbackImage, let fallbackIcon {
                return .complete(
                    titles,
                    images: .init(imageValues, fallback: fallbackImage),
                    icons: .init(iconValues, fallback: fallbackIcon)
                )
            }
            return .titled(titles)
        case (false, false):
            return .titled(titles)
        }
    }
}
