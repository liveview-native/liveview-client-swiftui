//
//  ContentShapeKinds.swift
//  FyreSwiftUI
//

import SwiftUI

extension ContentShapeKinds: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "interaction":
            self = .interaction
        #if !os(tvOS) && !os(watchOS)
        case "dragPreview":
            self = .dragPreview
        #endif
        case "accessibility":
            self = .accessibility
        default:
            return nil
        }
    }
}
