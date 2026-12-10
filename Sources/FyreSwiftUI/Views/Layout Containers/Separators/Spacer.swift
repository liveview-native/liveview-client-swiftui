//
//  Spacer.swift
//  FyreSwiftUI
//

import SwiftUI

extension EnvironmentValues {
    /// Tracks the enclosing Fyre stack axis so `Spacer` wrapped inside `AnyView`
    /// only expands along its parent stack's major axis, matching native SwiftUI.
    @Entry var fyreStackAxis: Axis? = nil
}

/// A view that expands to provide space between other views.
struct Spacer: View {
    let node: FyreNode

    @Environment(\.fyreStackAxis) private var stackAxis

    private var minLength: CGFloat? {
        FyreNumberParsing.parseNonNegativeCGFloat(node.attributeValue(for: "minLength"))
    }

    var body: some View {
        switch stackAxis {
        case .horizontal:
            SwiftUI.Spacer(minLength: minLength)
                .frame(height: 0)
        case .vertical:
            SwiftUI.Spacer(minLength: minLength)
                .frame(width: 0)
        case nil:
            SwiftUI.Spacer(minLength: minLength)
        }
    }
}
