//
//  Spacer.swift
//  FyreSwiftUI
//

import SwiftUI

/// A view that expands to provide space between other views.
struct Spacer: View {
    let node: FyreNode

    private var minLength: CGFloat? {
        node.attributeValue(for: "minLength").flatMap(Double.init).map { CGFloat($0) }
    }

    var body: some View {
        SwiftUI.Spacer(minLength: minLength)
    }
}
