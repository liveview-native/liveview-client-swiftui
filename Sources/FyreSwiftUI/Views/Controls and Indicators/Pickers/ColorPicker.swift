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

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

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
        if let selection = node.attributeValue(for: "selection")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selection.isEmpty {
            return selection
        }
        if let value = node.attributeValue(for: "value")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty {
            return value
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
                activeSession?.editControl(node.id, state: .color(cssValue: cssValue))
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
        }
        .disabled(isDisabled)
        #else
        EmptyView()
        #endif
    }
}
