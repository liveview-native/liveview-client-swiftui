//
//  Picker.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A control that picks one of multiple string-tagged values.
///
/// ## Attributes
/// * `selection` / `value` - Selected option tag string.
///
/// ## Children
/// * `content` (default) - Option elements (or `<Group>` / `<Section>` wrapping them).
/// * `label` - Describes the picker.
struct Picker: View {
    private static let maxUnwrapDepth = 64

    enum PickerItem: Identifiable {
        case option(id: String, node: FyreNode)
        case section(id: String, node: FyreNode, options: [FyreNode], header: [FyreNode], footer: [FyreNode])

        var id: String {
            switch self {
            case let .option(id, _):
                return id
            case let .section(id, _, _, _, _):
                return id
            }
        }
    }

    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var selectedValue: String {
        if case let .selection(values) = node.controlState {
            return values.first ?? ""
        }
        return node.attributeValue(for: "selection")
            ?? node.attributeValue(for: "value")
            ?? ""
    }

    private var selection: Binding<String> {
        Binding(
            get: { selectedValue },
            set: { newValue in
                guard !isDisabled, newValue != selectedValue else { return }
                activeSession?.editControl(node.id, state: .selection(values: [newValue]))
            }
        )
    }

    private var fallbackLabelText: String? {
        if let label = node.attributeValue(for: "label"), !label.isEmpty {
            return label
        }
        if let title = node.attributeValue(for: "title"), !title.isEmpty {
            return title
        }
        return nil
    }

    private func bucketChildren() -> (content: [FyreNode], label: [FyreNode]) {
        var content: [FyreNode] = []
        var label: [FyreNode] = []
        for child in node.children {
            switch child.attributes["template"] {
            case nil, "content":
                content.append(child)
            case "label":
                label.append(child)
            default:
                break
            }
        }
        return (content, label)
    }

    @MainActor
    static func collectItems(from nodes: [FyreNode], depth: Int = 0) -> [PickerItem] {
        guard depth <= maxUnwrapDepth else { return [] }
        var items: [PickerItem] = []

        for child in nodes where child.kind == .element {
            let hasExplicitTag = child.attributeValue(for: "tag") != nil
                || child.attributeValue(for: "value") != nil

            if child.tagName == "Group", !hasExplicitTag {
                items.append(contentsOf: collectItems(from: child.nonTemplateChildren(), depth: depth + 1))
            } else if child.tagName == "Section", !hasExplicitTag {
                var sectionContent: [FyreNode] = []
                var header: [FyreNode] = []
                var footer: [FyreNode] = []
                for sectionChild in child.children {
                    switch sectionChild.attributes["template"] {
                    case nil, "content":
                        sectionContent.append(sectionChild)
                    case "header":
                        header.append(sectionChild)
                    case "footer":
                        footer.append(sectionChild)
                    default:
                        break
                    }
                }
                let sectionOptions = collectFlatOptions(from: sectionContent, depth: depth + 1)
                items.append(.section(id: child.stableRenderID, node: child, options: sectionOptions, header: header, footer: footer))
            } else {
                items.append(.option(id: child.stableRenderID, node: child))
            }
        }
        return items
    }

    @MainActor
    private static func collectFlatOptions(from nodes: [FyreNode], depth: Int) -> [FyreNode] {
        guard depth <= maxUnwrapDepth else { return [] }
        var options: [FyreNode] = []
        for child in nodes where child.kind == .element {
            let hasExplicitTag = child.attributeValue(for: "tag") != nil
                || child.attributeValue(for: "value") != nil
            if child.tagName == "Group", !hasExplicitTag {
                options.append(contentsOf: collectFlatOptions(from: child.nonTemplateChildren(), depth: depth + 1))
            } else {
                options.append(child)
            }
        }
        return options
    }

    private func optionTag(for child: FyreNode) -> String {
        child.attributeValue(for: "tag")
            ?? child.attributeValue(for: "value")
            ?? String(describing: child.id)
    }

    var body: some View {
        let buckets = bucketChildren()
        let items = Self.collectItems(from: buckets.content)

        SwiftUI.Picker(selection: selection) {
            ForEach(items) { item in
                switch item {
                case let .option(_, option):
                    NodeView(node: option)
                        .tag(optionTag(for: option))
                case let .section(_, _, options, header, footer):
                    if !header.isEmpty && !footer.isEmpty {
                        SwiftUI.Section {
                            ForEach(options, id: \.stableRenderID) { option in
                                NodeView(node: option)
                                    .tag(optionTag(for: option))
                            }
                        } header: {
                            ForEach(header, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        } footer: {
                            ForEach(footer, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        }
                    } else if !header.isEmpty {
                        SwiftUI.Section {
                            ForEach(options, id: \.stableRenderID) { option in
                                NodeView(node: option)
                                    .tag(optionTag(for: option))
                            }
                        } header: {
                            ForEach(header, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        }
                    } else if !footer.isEmpty {
                        SwiftUI.Section {
                            ForEach(options, id: \.stableRenderID) { option in
                                NodeView(node: option)
                                    .tag(optionTag(for: option))
                            }
                        } footer: {
                            ForEach(footer, id: \.stableRenderID) { child in
                                NodeView(node: child)
                            }
                        }
                    } else {
                        SwiftUI.Section {
                            ForEach(options, id: \.stableRenderID) { option in
                                NodeView(node: option)
                                    .tag(optionTag(for: option))
                            }
                        }
                    }
                }
            }
        } label: {
            if !buckets.label.isEmpty {
                ForEach(buckets.label, id: \.stableRenderID) { child in
                    NodeView(node: child)
                }
            } else if let labelText = fallbackLabelText {
                SwiftUI.Text(labelText)
            } else {
                EmptyView()
            }
        }
        .disabled(isDisabled)
    }
}
