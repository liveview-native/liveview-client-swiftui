//
//  Group.swift
//  FyreSwiftUI
//

import SwiftUI

/// A collection of elements.
struct Group: View {
    let node: FyreNode

    var body: some View {
        SwiftUI.Group {
            node.childrenViews()
        }
    }
}
