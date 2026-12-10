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
/// * `content` (default) - Option elements (or a `<Group template="content">` wrapping them).
/// * `label` - Describes the picker.
struct Picker: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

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
                session?.editControl(node.id, state: .selection(values: [newValue]))
            }
        )
    }

    private var optionNodes: [FyreNode] {
        let contentNodes = node.childNodes(in: "content", default: true)
        var options: [FyreNode] = []
        for child in contentNodes {
            if child.kind == .element,
               child.tagName == "Group",
               child.attributeValue(for: "tag") == nil,
               child.attributeValue(for: "value") == nil {
                options.append(contentsOf: child.nonTemplateChildren().filter { $0.kind == .element })
            } else if child.kind == .element {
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
        SwiftUI.Picker(selection: selection) {
            ForEach(optionNodes) { child in
                NodeView(node: child)
                    .tag(optionTag(for: child))
            }
        } label: {
            if node.hasTemplate("label") {
                node.childrenViews(in: "label", default: false)
            } else if let labelText = node.attributeValue(for: "label") ?? node.attributeValue(for: "title") {
                SwiftUI.Text(labelText)
            } else {
                EmptyView()
            }
        }
    }
}
