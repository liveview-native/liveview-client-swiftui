//
//  ImageView.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Displays an SF Symbol or asset-catalog image with context-specific `Image` modifiers.
///
/// ## Attributes
/// * `systemName` - SF Symbol name.
/// * `name` - Asset catalog image name.
/// * `variableValue` - Optional symbol/image variable value in `0.0...1.0`.
/// * `decorative` - When set with `name`, creates a decorative image hidden from accessibility.
struct ImageView: View {
    private enum Source {
        case node(FyreNode)
        case image(SwiftUI.Image)
    }

    private let source: Source

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    init(node: FyreNode) {
        self.source = .node(node)
    }

    init(image: SwiftUI.Image) {
        self.source = .image(image)
    }

    private var systemName: String? {
        guard case let .node(node) = source else { return nil }
        return node.attributeValue(for: "systemName")
    }

    private var name: String? {
        guard case let .node(node) = source else { return nil }
        return node.attributeValue(for: "name")
    }

    private var variableValue: Double? {
        guard case let .node(node) = source,
              let parsed = FyreNumberParsing.parseDouble(node.attributeValue(for: "variableValue")) else {
            return nil
        }
        return min(max(parsed, 0.0), 1.0)
    }

    private var isDecorative: Bool {
        guard case let .node(node) = source else { return false }
        return node.boolAttribute("decorative")
    }

    @ViewBuilder
    var body: some View {
        if let baseImage = resolvedImage(using: modifierParser) {
            switch source {
            case let .node(node):
                if let style = node.style, !style.isEmpty, let modifierParser {
                    let parsed = modifierParser.parse(style)
                    let _ = FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: session)
                    let (modifiedImage, viewModifiers) = parsed.applyToImage(baseImage)
                    modifiedImage.modifier(viewModifiers)
                } else {
                    baseImage
                }
            case .image:
                baseImage
            }
        }
    }

    /// Returns the image with image-specific modifiers applied (for embedding inside `Text` or `SharePreview`).
    var imageContent: SwiftUI.Image? {
        imageContent(using: nil)
    }

    func imageContent(using parser: ModifierParser?) -> SwiftUI.Image? {
        guard var result = resolvedImage(using: parser) else { return nil }
        if case let .node(node) = source,
           let style = node.style, !style.isEmpty {
            let parsed = parser?.parse(style) ?? ModifierParser.parseStatic(style)
            let (modifiedImage, _) = parsed.applyToImage(result)
            result = modifiedImage
        }
        return result
    }

    private func resolvedImage(using parser: ModifierParser?) -> SwiftUI.Image? {
        switch source {
        case .node:
            if let systemName {
                return SwiftUI.Image(systemName: systemName, variableValue: variableValue)
            } else if let name {
                if isDecorative {
                    return SwiftUI.Image(decorative: name)
                } else if let variableValue {
                    if let label = resolvedLabel(using: parser) {
                        return SwiftUI.Image(name, variableValue: variableValue, label: label)
                    } else {
                        return SwiftUI.Image(name, variableValue: variableValue)
                    }
                } else {
                    if let label = resolvedLabel(using: parser) {
                        return SwiftUI.Image(name, label: label)
                    } else {
                        return SwiftUI.Image(name)
                    }
                }
            } else {
                return nil
            }
        case let .image(image):
            return image
        }
    }

    private func resolvedLabel(using parser: ModifierParser?) -> SwiftUI.Text? {
        guard case let .node(node) = source,
              let labelNode = node.nonTemplateChildren().first else {
            return nil
        }

        switch labelNode.kind {
        case .element:
            return TextView(node: labelNode).textContent(using: parser)
        case .text:
            let trimmed = labelNode.textValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : SwiftUI.Text(verbatim: trimmed)
        default:
            return nil
        }
    }
}

extension ImageView {
    enum Mode {
        case symbol(String)
        case asset(String)
    }
}
