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
    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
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
                FyreControlHelpers.editControl(
                    node,
                    state: .selection(values: [newValue]),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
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
        for child in node.children where child.isRenderableInContainer {
            switch child.templateName {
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
        var seenCounts: [FyreRenderID: Int] = [:]
        return collectItems(from: nodes, depth: depth, seenCounts: &seenCounts)
    }

    @MainActor
    private static func collectItems(
        from nodes: [FyreNode],
        depth: Int,
        seenCounts: inout [FyreRenderID: Int]
    ) -> [PickerItem] {
        guard depth <= maxUnwrapDepth else { return [] }
        var items: [PickerItem] = []

        func uniqueID(for child: FyreNode) -> String {
            let baseID = child.baseRenderID
            let ordinal = seenCounts[baseID, default: 0]
            seenCounts[baseID] = ordinal + 1
            return (ordinal == 0 ? baseID : baseID.withDuplicateOrdinal(ordinal)).stringRepresentation
        }

        for child in nodes where child.kind == .element {
            let hasExplicitTag = child.attributeValue(for: "tag") != nil
                || child.attributeValue(for: "value") != nil
                || child.hasExplicitStyleTag()

            if child.tagName == "Group", !hasExplicitTag {
                items.append(contentsOf: collectItems(from: child.nonTemplateChildren(), depth: depth + 1, seenCounts: &seenCounts))
            } else if child.tagName == "Section", !hasExplicitTag {
                var sectionContent: [FyreNode] = []
                var header: [FyreNode] = []
                var footer: [FyreNode] = []
                for sectionChild in child.children where sectionChild.isRenderableInContainer {
                    switch sectionChild.templateName {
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
                items.append(.section(id: uniqueID(for: child), node: child, options: sectionOptions, header: header, footer: footer))
            } else {
                items.append(.option(id: uniqueID(for: child), node: child))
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
                || child.hasExplicitStyleTag()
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
            ?? child.explicitStyleStringTag(using: activeModifierParser)
            ?? String(describing: child.id)
    }

    @ViewBuilder
    private func optionView(for option: FyreNode) -> some View {
        if option.attributeValue(for: "tag") == nil
            && option.attributeValue(for: "value") == nil
            && option.hasExplicitStyleTag(using: activeModifierParser)
        {
            NodeView(node: option)
                .environment(\.fyreStackAxis, nil)
        } else {
            NodeView(node: option)
                .environment(\.fyreStackAxis, nil)
                .tag(optionTag(for: option))
        }
    }

    var body: some View {
        let buckets = bucketChildren()
        let items = Self.collectItems(from: buckets.content)

        SwiftUI.Picker(selection: selection) {
            ForEach(items) { item in
                switch item {
                case let .option(_, option):
                    optionView(for: option)
                case let .section(_, sectionNode, options, header, footer):
                    let disambiguatedOptions = FyreNode.disambiguatedChildren(options)
                    let disambiguatedHeader = FyreNode.disambiguatedChildren(header)
                    let disambiguatedFooter = FyreNode.disambiguatedChildren(footer)

                    SwiftUI.Group {
                        if !disambiguatedHeader.isEmpty && !disambiguatedFooter.isEmpty {
                            SwiftUI.Section {
                                ForEach(disambiguatedOptions) { optItem in
                                    optionView(for: optItem.node)
                                }
                            } header: {
                                ForEach(disambiguatedHeader) { childItem in
                                    NodeView(node: childItem.node)
                                }
                                .environment(\.fyreStackAxis, nil)
                            } footer: {
                                ForEach(disambiguatedFooter) { childItem in
                                    NodeView(node: childItem.node)
                                }
                                .environment(\.fyreStackAxis, nil)
                            }
                        } else if !disambiguatedHeader.isEmpty {
                            SwiftUI.Section {
                                ForEach(disambiguatedOptions) { optItem in
                                    optionView(for: optItem.node)
                                }
                            } header: {
                                ForEach(disambiguatedHeader) { childItem in
                                    NodeView(node: childItem.node)
                                }
                                .environment(\.fyreStackAxis, nil)
                            }
                        } else if !disambiguatedFooter.isEmpty {
                            SwiftUI.Section {
                                ForEach(disambiguatedOptions) { optItem in
                                    optionView(for: optItem.node)
                                }
                            } footer: {
                                ForEach(disambiguatedFooter) { childItem in
                                    NodeView(node: childItem.node)
                                }
                                .environment(\.fyreStackAxis, nil)
                            }
                        } else {
                            SwiftUI.Section {
                                ForEach(disambiguatedOptions) { optItem in
                                    optionView(for: optItem.node)
                                }
                            }
                        }
                    }
                    .modifier(FyreUnwrappedElementModifier(node: sectionNode))
                }
            }
        } label: {
            if !buckets.label.isEmpty {
                ForEach(FyreNode.disambiguatedChildren(buckets.label)) { item in
                    NodeView(node: item.node)
                }
                .environment(\.fyreStackAxis, nil)
            } else if let labelText = fallbackLabelText {
                SwiftUI.Text(labelText)
            } else {
                EmptyView()
            }
        }
    }
}
