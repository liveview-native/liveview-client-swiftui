//
//  ColorPicker.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// Presents a system color picker when tapped.
///
/// ## Attributes
/// * `selection` / `value` - CSS color (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb()`, `rgba()`, or named color).
/// * `supportsOpacity` - Enables transparent color selection (defaults to `true`).
struct ColorPicker: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var supportsOpacity: Bool {
        guard node.attributeValue(for: "supportsOpacity") != nil else {
            return true
        }
        return node.boolAttribute("supportsOpacity")
    }

    private var currentCSSColor: String {
        if case let .color(cssValue) = node.controlState, !cssValue.isEmpty {
            return cssValue
        }
        return node.attributeValue(for: "selection")
            ?? node.attributeValue(for: "value")
            ?? "#000000"
    }

    private var color: Binding<CGColor> {
        Binding(
            get: {
                FyreCSSColor.cgColor(from: currentCSSColor, supportsOpacity: supportsOpacity)
            },
            set: { newValue in
                let cssValue = FyreCSSColor.cssValue(from: newValue, supportsOpacity: supportsOpacity)
                session?.editControl(node.id, state: .color(cssValue: cssValue))
            }
        )
    }

    var body: some View {
        #if os(iOS) || os(macOS)
        SwiftUI.ColorPicker(
            selection: color,
            supportsOpacity: supportsOpacity
        ) {
            node.childrenViews()
        }
        #else
        EmptyView()
        #endif
    }
}
