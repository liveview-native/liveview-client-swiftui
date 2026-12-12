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
    @Environment(\.fyreContext) private var fyreContext

    init(node: FyreNode) {
        self.source = .node(node)
    }

    init(image: SwiftUI.Image) {
        self.source = .image(image)
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var systemName: String? {
        guard case let .node(node) = source,
              let raw = node.attributeValue(for: "systemName"),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var name: String? {
        guard case let .node(node) = source,
              let raw = node.attributeValue(for: "name"),
              !raw.isEmpty else {
            return nil
        }
        return raw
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
        let parser = activeModifierParser
        if let baseImage = resolvedImage(using: parser) {
            switch source {
            case let .node(node):
                let (modifiedImage, viewModifiers): (SwiftUI.Image, ModifierCollection) = {
                    guard node.hasEffectiveStyle else {
                        return (baseImage, .empty)
                    }
                    let parsed = parser?.parse(for: node)
                        ?? ModifierParser.parseStatic(for: node)
                    if parsed.hasIssues {
                        FyreDiagnostics.reportModifierIssues(parsed, style: node.effectiveStyleDescription, on: node, session: activeSession)
                    }
                    return parsed.applyToImage(baseImage)
                }()
                modifiedImage.modifier(viewModifiers)
            case .image:
                baseImage
            }
        }
    }

    /// Returns the image with image-specific modifiers applied (for embedding inside `Text` or `SharePreview`).
    var imageContent: SwiftUI.Image? {
        imageContent(using: nil, session: nil)
    }

    func imageContent(using parser: ModifierParser?, session: FyreTabSession? = nil) -> SwiftUI.Image? {
        guard var result = resolvedImage(using: parser) else { return nil }
        if case let .node(node) = source, node.hasEffectiveStyle {
            let parsed = parser?.parse(for: node)
                ?? ModifierParser.parseStatic(for: node)
            if parsed.hasIssues {
                FyreDiagnostics.reportModifierIssues(parsed, style: node.effectiveStyleDescription, on: node, session: session)
            }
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
                    return SwiftUI.Image(decorative: name, variableValue: variableValue)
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

    func resolvedLabel(using parser: ModifierParser?) -> SwiftUI.Text? {
        guard case let .node(node) = source else {
            return nil
        }

        for child in node.nonTemplateChildren() {
            switch child.kind {
            case .comment, .template:
                continue
            case .text:
                let trimmed = child.textValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return SwiftUI.Text(verbatim: trimmed)
                }
            case .element:
                return TextView(node: child).textContent(using: parser)
            default:
                continue
            }
        }
        return nil
    }
}

extension ImageView {
    enum Mode {
        case symbol(String)
        case asset(String)
    }
}
