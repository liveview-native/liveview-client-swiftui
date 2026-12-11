//
//  EditButton.swift
//  FyreSwiftUI
//

#if os(iOS)
import SwiftUI
import FyreBridge

/// Toggles SwiftUI `EditMode` for surrounding editable `<List>` views on iOS and iPadOS.
struct EditButton: View {
    let node: FyreNode

    init(node: FyreNode) {
        self.node = node
    }

    var body: some View {
        SwiftUI.EditButton()
    }
}
#endif
