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

    var body: some View {
        #if os(iOS) || os(macOS)
        SwiftUI.PasteButton(payloadType: String.self) { strings in
            Task { @MainActor in
                session?.dispatchCustomEvent(
                    node.id,
                    name: "paste",
                    detail: ["strings": strings]
                )
            }
        }
        #else
        EmptyView()
        #endif
    }
}
