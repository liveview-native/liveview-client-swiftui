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
        if let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            return decoded
        }
        return trimmed
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var labelNodes: [FyreNode] {
        node.childNodes(in: "label", default: true).filter { child in
            if child.kind == .element && child.tagName == "SharePreview" {
                return false
            }
            if child.kind == .text && child.textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }
            return true
        }
    }

    var body: some View {
        #if !os(tvOS)
        let useDefaultLabel = labelNodes.isEmpty
        let subjectText = subject.map(SwiftUI.Text.init)
        let messageText = message.map(SwiftUI.Text.init)

        if let items, !items.isEmpty {
            let previews = previews(for: items)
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
                        label
                    }
                case let .titled(titles):
                    SwiftUI.ShareLink(
                        items: items,
                        subject: subjectText,
                        message: messageText
                    ) { shareItem in
                        SharePreview(titles.value(for: shareItem))
                    } label: {
                        label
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
                        label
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
                        label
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
                        label
                    }
                }
            }
        } else if let item, !item.isEmpty {
            let previewBranch = previews(for: [item])
            if let shareURL = parsedShareURL(from: item) {
                if let previewBranch {
                    singleItemShareLinkWithPreview(
                        item: shareURL,
                        previewKey: item,
                        previewBranch: previewBranch,
                        useDefaultLabel: useDefaultLabel,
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
                        label
                    }
                }
            } else {
                if let previewBranch {
                    singleItemShareLinkWithPreview(
                        item: item,
                        previewKey: item,
                        previewBranch: previewBranch,
                        useDefaultLabel: useDefaultLabel,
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
                        label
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
        useDefaultLabel: Bool,
        subject: SwiftUI.Text?,
        message: SwiftUI.Text?
    ) -> some View {
        if useDefaultLabel {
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
                    label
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
                    label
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
                    label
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
                    label
                }
            }
        }
    }
    #endif

    private func parsedShareURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme, !scheme.isEmpty else {
            return nil
        }
        if scheme == "http" || scheme == "https" {
            return url.host != nil ? url : nil
        }
        return url
    }

    private var label: some View {
        ForEach(labelNodes) { child in
            NodeView(node: child)
        }
    }

    private enum PreviewBranch<Item: Hashable> {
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

    private func previews(for items: [String]) -> PreviewBranch<String>? {
        var previews: ([String: PreviewData], default: PreviewData?) = node.children
            .filter { $0.kind == .element && $0.tagName == "SharePreview" }
            .reduce(into: ([:], default: nil)) { pairs, element in
                let title = element.attributeValue(for: "title") ?? ""
                let image = element.children
                    .first { $0.attributeValue(for: "template") == "image" }
                    .flatMap { ImageView(node: $0).imageContent(using: modifierParser) }
                let icon = element.children
                    .first { $0.attributeValue(for: "template") == "icon" }
                    .flatMap { ImageView(node: $0).imageContent(using: modifierParser) }

                let data = PreviewData(title: title, image: image, icon: icon)
                if let itemKey = element.attributeValue(for: "item") {
                    pairs.0[itemKey] = data
                } else {
                    pairs.1 = data
                }
            }

        guard !previews.0.isEmpty || previews.1 != nil else { return nil }

        if previews.default == nil && Set(previews.0.keys) != Set(items) {
            previews.default = PreviewData(title: "", image: nil, icon: nil)
        }

        let allSharePreviews = Array(previews.0.values) + (previews.default.map { [$0] } ?? [])
        let hasAllImages = allSharePreviews.allSatisfy { $0.image != nil }
        let hasAllIcons = allSharePreviews.allSatisfy { $0.icon != nil }

        let titleFallback = previews.default?.title ?? previews.0.values.first?.title ?? ""
        let titles = PreviewBranch<String>.Properties(
            previews.0.mapValues(\.title),
            fallback: titleFallback
        )

        let imageValues = previews.0.compactMapValues(\.image)
        let iconValues = previews.0.compactMapValues(\.icon)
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
