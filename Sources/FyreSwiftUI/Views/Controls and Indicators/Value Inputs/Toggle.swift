//
//  Toggle.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A form element that controls a boolean value.
///
/// ## Attributes
/// * `isOn` / `checked`
struct Toggle: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    @MainActor
    static func resolveIsOn(for node: FyreNode) -> Bool {
        if case let .checked(value) = node.controlState {
            return value
        }
        if node.attributeValue(for: "isOn") != nil {
            return node.boolAttribute("isOn")
        }
        return node.boolAttribute("checked")
    }

    private var currentIsOn: Bool {
        Self.resolveIsOn(for: node)
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { currentIsOn },
            set: { newValue in
                guard !isDisabled, newValue != currentIsOn else { return }
                FyreControlHelpers.editControl(
                    node,
                    state: .checked(newValue),
                    session: session,
                    fyreContext: fyreContext,
                    isFrozenSnapshot: isFrozenSnapshot
                )
            }
        )
    }

    var body: some View {
        SwiftUI.Toggle(isOn: isOn) {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}
