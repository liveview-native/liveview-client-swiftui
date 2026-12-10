//
//  Form.swift
//  FyreSwiftUI
//

import SwiftUI

/// A container for grouping labeled form controls in a consistent style.
struct Form: View {
    let node: FyreNode

    var body: some View {
        SwiftUI.Form {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}
