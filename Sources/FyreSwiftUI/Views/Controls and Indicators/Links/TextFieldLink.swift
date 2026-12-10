//
//  TextFieldLink.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Requests text input via a link/prompt control and submits it through `FyreTabSession.editControl`.
///
/// ## Attributes
/// * `prompt` - Describes the text input being requested.
/// * `value` - Initial or current text value.
struct TextFieldLink: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    #if !os(watchOS)
    @State private var isPresentingInput = false
    @State private var draftText = ""
    #endif

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var prompt: String? {
        node.attributeValue(for: "prompt")
    }

    private var currentValue: String {
        if case let .text(value, _, _) = node.controlState {
            return value
        }
        return node.attributeValue(for: "value") ?? node.attributeValue(for: "text") ?? ""
    }

    private var meaningfulChildren: [FyreNode] {
        node.renderableNonTemplateChildren()
    }

    @ViewBuilder
    private var labelView: some View {
        let children = meaningfulChildren
        if children.isEmpty {
            SwiftUI.Text(prompt ?? "")
        } else {
            ForEach(FyreNode.disambiguatedChildren(children)) { item in
                NodeView(node: item.node)
            }
            .environment(\.fyreStackAxis, nil)
        }
    }

    #if os(macOS)
    private func submitMacOSDraft() {
        isPresentingInput = false
        guard !isDisabled else { return }
        FyreControlHelpers.editControl(
            node,
            state: .text(value: draftText),
            session: session,
            fyreContext: fyreContext,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }
    #endif

    var body: some View {
        #if os(watchOS)
        SwiftUI.TextFieldLink(
            prompt: prompt.map(SwiftUI.Text.init)
        ) {
            labelView
        } onSubmit: { newValue in
            guard !isDisabled else { return }
            FyreControlHelpers.editControl(
                node,
                state: .text(value: newValue),
                session: session,
                fyreContext: fyreContext,
                isFrozenSnapshot: isFrozenSnapshot
            )
        }
        #elseif os(macOS)
        SwiftUI.Button {
            guard !isDisabled else { return }
            draftText = currentValue
            isPresentingInput = true
        } label: {
            labelView
                .environment(\.fyreStackAxis, nil)
        }
        .popover(isPresented: $isPresentingInput) {
            SwiftUI.VStack(alignment: .leading, spacing: 12) {
                if let prompt, !prompt.isEmpty {
                    SwiftUI.Text(prompt)
                        .font(.headline)
                }
                SwiftUI.TextField(prompt ?? "", text: $draftText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        submitMacOSDraft()
                    }
                SwiftUI.HStack {
                    SwiftUI.Spacer()
                    SwiftUI.Button("Cancel", role: .cancel) {
                        isPresentingInput = false
                    }
                    SwiftUI.Button("OK") {
                        submitMacOSDraft()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
            .frame(minWidth: 260)
        }
        #else
        SwiftUI.Button {
            guard !isDisabled else { return }
            draftText = currentValue
            isPresentingInput = true
        } label: {
            labelView
                .environment(\.fyreStackAxis, nil)
        }
        .alert(prompt ?? "", isPresented: $isPresentingInput) {
            SwiftUI.TextField(prompt ?? "", text: $draftText)
            SwiftUI.Button("OK") {
                guard !isDisabled else { return }
                FyreControlHelpers.editControl(
                    node,
                    state: .text(value: draftText),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
            SwiftUI.Button("Cancel", role: .cancel) {}
        }
        #endif
    }
}
