//
//  TextEditor.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A multi-line, long-form text editor.
///
/// ## Attributes
/// * `value` / `text`
struct TextEditor: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var isFocused: Bool

    private var currentText: String {
        if case let .text(value, _, _) = node.controlState {
            return value
        }
        return node.attributeValue(for: "value")
            ?? node.attributeValue(for: "text")
            ?? ""
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { currentText },
            set: { newValue in
                session?.editControl(node.id, state: .text(value: newValue))
            }
        )
    }

    var body: some View {
        #if os(iOS) || os(macOS)
        SwiftUI.TextEditor(text: textBinding)
            .focused($isFocused)
            .onAppear {
                let shouldFocus = session?.store.focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
            .onChange(of: isFocused) { _, focused in
                guard let session else { return }
                if focused {
                    if session.store.focusedNodeID != node.id {
                        session.setFocus(node.id)
                    }
                } else if session.store.focusedNodeID == nil || session.store.focusedNodeID == node.id {
                    session.setFocus(nil)
                }
            }
            .onChange(of: session?.store.focusedNodeID) { _, focusedNodeID in
                let shouldFocus = focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
        #else
        EmptyView()
        #endif
    }
}
