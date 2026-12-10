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
    @Environment(\.fyreContext) private var fyreContext
    @FocusState private var isFocused: Bool
    @State private var draftState = FyreTextDraftState()

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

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
            get: {
                draftState.displayedText(authoritative: currentText)
            },
            set: { newValue in
                guard !isDisabled else { return }
                let shouldDispatch = draftState.applyLocalEdit(
                    newValue,
                    authoritative: currentText,
                    isDisabled: isDisabled,
                    hasSession: activeSession != nil
                )
                if shouldDispatch {
                    activeSession?.editControl(node.id, state: .text(value: newValue))
                }
            }
        )
    }

    var body: some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        SwiftUI.TextEditor(text: textBinding)
            .disabled(isDisabled)
            .focused($isFocused)
            .onAppear {
                if !draftState.hasLocalDraft || !isFocused {
                    draftState.syncFromAuthoritative(currentText)
                }
                let shouldFocus = !isDisabled && activeSession?.store.focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
            .onChange(of: currentText) { _, updatedText in
                draftState.handleAuthoritativeChange(updatedText, isFocused: isFocused)
            }
            .onChange(of: isDisabled) { _, disabled in
                if disabled && isFocused {
                    isFocused = false
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    draftState.handleBlur()
                }
                guard let activeSession else { return }
                if focused {
                    guard !isDisabled else {
                        isFocused = false
                        return
                    }
                    if activeSession.store.focusedNodeID != node.id {
                        activeSession.setFocus(node.id)
                    }
                } else {
                    let targetNodeID = node.id
                    Task { @MainActor in
                        if !isFocused && activeSession.store.focusedNodeID == targetNodeID {
                            activeSession.setFocus(nil)
                        }
                    }
                }
            }
            .onChange(of: activeSession?.store.focusedNodeID) { _, focusedNodeID in
                let shouldFocus = !isDisabled && focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
        #else
        EmptyView()
        #endif
    }
}
