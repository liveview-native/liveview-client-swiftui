//
//  Spacer.swift
//  FyreSwiftUI
//

import SwiftUI

/// A view that expands to provide space between other views.
struct Spacer: View {
    let node: FyreNode

    private var minLength: CGFloat? {
        FyreNumberParsing.parseNonNegativeCGFloat(node.attributeValue(for: "minLength"))
    }

    var body: some View {
        SwiftUI.Spacer(minLength: minLength)
    }
}
