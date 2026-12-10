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
    private struct ControlSyncSnapshot: Equatable {
        let revision: UInt64
        let text: String
    }

    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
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
                let displayed = draftState.displayedText(authoritative: currentText)
                guard newValue != displayed || newValue != currentText else {
                    return
                }
                let shouldDispatch = draftState.applyLocalEdit(
                    newValue,
                    authoritative: currentText,
                    isDisabled: isDisabled,
                    hasSession: activeSession != nil
                )
                if shouldDispatch || activeSession == nil {
                    FyreControlHelpers.editControl(
                        node,
                        state: .text(value: newValue),
                        session: session,
                        fyreContext: fyreContext,
                        isFrozenSnapshot: isFrozenSnapshot
                    )
                }
            }
        )
    }

    var body: some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        SwiftUI.TextEditor(text: textBinding)
            .focused($isFocused)
            .onAppear {
                if !draftState.hasLocalDraft || !isFocused {
                    draftState.syncFromAuthoritative(
                        currentText,
                        serverSyncRevision: node.serverControlSyncRevision
                    )
                }
                let shouldFocus = !isDisabled && activeSession?.store.focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
            .onChange(of: node.id) { _, _ in
                draftState.syncFromAuthoritative(
                    currentText,
                    serverSyncRevision: node.serverControlSyncRevision
                )
            }
            .onChange(of: node.instanceID) { _, _ in
                draftState.syncFromAuthoritative(
                    currentText,
                    serverSyncRevision: node.serverControlSyncRevision
                )
            }
            .onChange(of: ControlSyncSnapshot(revision: node.serverControlSyncRevision, text: currentText)) { _, snapshot in
                draftState.handleAuthoritativeChange(
                    snapshot.text,
                    isFocused: isFocused,
                    serverSyncRevision: snapshot.revision
                )
            }
            .onChange(of: isDisabled) { _, disabled in
                if disabled && isFocused {
                    isFocused = false
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    draftState.handleBlur(
                        authoritative: currentText,
                        serverSyncRevision: node.serverControlSyncRevision
                    )
                }
                guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
                guard let activeSession else { return }
                if focused {
                    guard !isDisabled else {
                        isFocused = false
                        return
                    }
                    if activeSession.pendingFocusNodeID != node.id {
                        activeSession.setFocus(node.id)
                    }
                } else {
                    let targetNodeID = node.id
                    Task { @MainActor in
                        if !isFocused && activeSession.pendingFocusNodeID == targetNodeID {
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
