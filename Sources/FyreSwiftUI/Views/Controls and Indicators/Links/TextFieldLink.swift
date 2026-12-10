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

    #if !os(watchOS)
    @State private var isPresentingInput = false
    @State private var draftText = ""
    #endif

    private var prompt: String? {
        node.attributeValue(for: "prompt")
    }

    private var currentValue: String {
        if case let .text(value, _, _) = node.controlState {
            return value
        }
        return node.attributeValue(for: "value") ?? node.attributeValue(for: "text") ?? ""
    }

    var body: some View {
        #if os(watchOS)
        SwiftUI.TextFieldLink(
            prompt: prompt.map(SwiftUI.Text.init)
        ) {
            node.childrenViews()
        } onSubmit: { newValue in
            session?.editControl(node.id, state: .text(value: newValue))
        }
        #else
        SwiftUI.Button {
            draftText = currentValue
            isPresentingInput = true
        } label: {
            node.childrenViews()
        }
        .alert(prompt ?? "", isPresented: $isPresentingInput) {
            SwiftUI.TextField(prompt ?? "", text: $draftText)
            SwiftUI.Button("OK") {
                session?.editControl(node.id, state: .text(value: draftText))
            }
            SwiftUI.Button("Cancel", role: .cancel) {}
        }
        #endif
    }
}
