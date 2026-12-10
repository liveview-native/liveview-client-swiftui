//
//  AsyncImage.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Displays an image asynchronously loaded from a URL with context-specific `Image` modifiers.
///
/// ## Attributes
/// * `url` - Image URL to load.
/// * `scale` - Display scale (defaults to `1.0`).
/// * `image` - When used inside a `phase.success` template, renders the loaded `Image`.
/// * `error` - When used inside a `phase.failure` template, renders the error message.
///
/// ## Templates
/// * `phase.empty`
/// * `phase.success`
/// * `phase.failure`
struct AsyncImage: View {
    let node: FyreNode

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.asyncImagePhase) private var phase

    init(node: FyreNode) {
        self.node = node
    }

    private var url: String? {
        node.attributeValue(for: "url") ?? node.attributeValue(for: "src")
    }

    private var scale: CGFloat {
        guard let parsed = FyreNumberParsing.parseDouble(node.attributeValue(for: "scale")),
              parsed > 0 else {
            return 1.0
        }
        return CGFloat(parsed)
    }

    private var isImagePlaceholder: Bool {
        node.boolAttribute("image")
    }

    private var isErrorPlaceholder: Bool {
        node.boolAttribute("error")
    }

    var body: some View {
        if isImagePlaceholder {
            if case let .success(image) = phase {
                applyModifiers(to: image)
            }
        } else if isErrorPlaceholder {
            if case let .failure(error) = phase {
                SwiftUI.Text(verbatim: error.localizedDescription)
            }
        } else {
            asyncImage
        }
    }

    @ViewBuilder
    private func applyModifiers(to image: SwiftUI.Image) -> some View {
        if let style = node.style, !style.isEmpty, let modifierParser {
            let parsed = modifierParser.parse(style)
            let (modifiedImage, viewModifiers) = parsed.applyToImage(image)
            modifiedImage.modifier(viewModifiers)
        } else {
            image
        }
    }

    private var asyncImage: some View {
        SwiftUI.AsyncImage(
            url: url.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) },
            scale: scale,
            transaction: SwiftUI.Transaction()
        ) { phase in
            SwiftUI.Group {
                switch phase {
                case .empty:
                    if node.hasTemplate("phase.empty") {
                        node.childrenViews(in: "phase.empty", default: false)
                    } else {
                        SwiftUI.ProgressView().progressViewStyle(.circular)
                    }
                case .success(let image):
                    if node.hasTemplate("phase.success") {
                        node.childrenViews(in: "phase.success", default: false)
                    } else {
                        applyModifiers(to: image)
                    }
                case .failure(let error):
                    if node.hasTemplate("phase.failure") {
                        node.childrenViews(in: "phase.failure", default: false)
                    } else {
                        SwiftUI.Text(verbatim: error.localizedDescription)
                    }
                @unknown default:
                    EmptyView()
                }
            }
            .environment(\.asyncImagePhase, phase)
        }
    }
}

private extension EnvironmentValues {
    @Entry var asyncImagePhase: AsyncImagePhase = .empty
}
