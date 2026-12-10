//
//  PasteButton.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Dispatches a `"paste"` custom event with the clipboard's `String` contents when tapped.
struct PasteButton: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    var body: some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        SwiftUI.PasteButton(payloadType: String.self) { strings in
            Task { @MainActor in
                guard !isDisabled else { return }
                activeSession?.dispatchCustomEvent(
                    node.id,
                    name: "paste",
                    detail: ["strings": strings]
                )
            }
        }
        .disabled(isDisabled)
        #else
        EmptyView()
        #endif
    }
}
