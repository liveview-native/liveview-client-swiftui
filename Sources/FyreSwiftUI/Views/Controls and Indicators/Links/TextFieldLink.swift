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

    #if !os(watchOS)
    @State private var isPresentingInput = false
    @State private var draftText = ""
    #endif

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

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
        node.nonTemplateChildren().filter { child in
            switch child.kind {
            case .comment:
                return false
            case .text:
                return !child.textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            default:
                return true
            }
        }
    }

    @ViewBuilder
    private var labelView: some View {
        let children = meaningfulChildren
        if children.isEmpty {
            SwiftUI.Text(prompt ?? "")
        } else {
            ForEach(children, id: \.stableRenderID) { child in
                NodeView(node: child)
            }
        }
    }

    #if os(macOS)
    private func submitMacOSDraft() {
        isPresentingInput = false
        guard !isDisabled else { return }
        activeSession?.editControl(node.id, state: .text(value: draftText))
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
            activeSession?.editControl(node.id, state: .text(value: newValue))
        }
        .disabled(isDisabled)
        #elseif os(macOS)
        SwiftUI.Button {
            guard !isDisabled else { return }
            draftText = currentValue
            isPresentingInput = true
        } label: {
            labelView
                .environment(\.fyreStackAxis, nil)
        }
        .disabled(isDisabled)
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
        .disabled(isDisabled)
        .alert(prompt ?? "", isPresented: $isPresentingInput) {
            SwiftUI.TextField(prompt ?? "", text: $draftText)
            SwiftUI.Button("OK") {
                guard !isDisabled else { return }
                activeSession?.editControl(node.id, state: .text(value: draftText))
            }
            SwiftUI.Button("Cancel", role: .cancel) {}
        }
        #endif
    }
}
