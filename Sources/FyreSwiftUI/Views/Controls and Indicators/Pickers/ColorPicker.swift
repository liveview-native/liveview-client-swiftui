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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var supportsOpacity: Bool {
        guard node.attributeValue(for: "supportsOpacity") != nil else {
            return true
        }
        return node.boolAttribute("supportsOpacity")
    }

    private var currentCSSColor: String {
        if case let .color(cssValue) = node.controlState,
           !cssValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return cssValue
        }
        for key in ["selection", "value", "color"] {
            if let raw = node.attributeValue(for: key)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty {
                return raw
            }
        }
        return "#000000"
    }

    private var color: Binding<CGColor> {
        Binding(
            get: {
                FyreCSSColor.cgColor(from: currentCSSColor, supportsOpacity: supportsOpacity)
            },
            set: { newValue in
                guard !isDisabled else { return }
                let cssValue = FyreCSSColor.cssValue(from: newValue, supportsOpacity: supportsOpacity)
                let currentNormalized = FyreCSSColor.cssValue(
                    from: FyreCSSColor.cgColor(from: currentCSSColor, supportsOpacity: supportsOpacity),
                    supportsOpacity: supportsOpacity
                )
                guard cssValue != currentNormalized else { return }
                FyreControlHelpers.editControl(
                    node,
                    state: .color(cssValue: cssValue),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    var body: some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        SwiftUI.ColorPicker(
            selection: color,
            supportsOpacity: supportsOpacity
        ) {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
        #else
        EmptyView()
        #endif
    }
}
