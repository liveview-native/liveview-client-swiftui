//
//  Button.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// `<Button>`, activates the bound Fyre element when tapped.
///
/// ## Attributes
/// * `role` - Optional semantic role (`destructive`, `cancel`, `close`, `confirm`).
struct Button: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @Environment(\.fyreLifecycleActionHandler) private var lifecycleActionHandler

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var role: ButtonRole? {
        node.attributeValue(for: "role", strategy: .buttonRole)
    }

    var body: some View {
        SwiftUI.Button(role: role) {
            guard !isDisabled else { return }
            if let lifecycleActionHandler,
               let rawAction = node.attributeValue(for: "action")?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               let localAction = FyreLifecycleLocalAction(rawValue: rawAction)
            {
                lifecycleActionHandler(localAction)
                return
            }
            FyreControlHelpers.activate(
                node,
                session: session,
                fyreContext: fyreContext,
                isFrozenSnapshot: isFrozenSnapshot
            )
        } label: {
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}

extension ParseStrategy where Self == ButtonRoleParseStrategy {
    static var buttonRole: ButtonRoleParseStrategy { ButtonRoleParseStrategy() }
}

struct ButtonRoleParseStrategy: ParseStrategy, Sendable {
    typealias ParseInput = String
    typealias ParseOutput = ButtonRole

    func parse(_ value: String) throws -> ButtonRole {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedValue = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed

        switch normalizedValue {
        case "cancel":
            return .cancel
        case "destructive":
            return .destructive
        case "close":
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return .close
            }
            throw FyreControlParseError()
        case "confirm":
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return .confirm
            }
            throw FyreControlParseError()
        default:
            throw FyreControlParseError()
        }
    }
}
