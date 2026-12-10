//
//  ProjectionTransform.swift
//  FyreSwiftUI
//

import SwiftUI

extension ProjectionTransform: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle ProjectionTransform(...) constructor calls
        if case .call(let functionCall) = syntax,
           functionCall.name == "ProjectionTransform" {
            let args = functionCall.arguments

            // ProjectionTransform() - identity
            if args.isEmpty {
                self = ProjectionTransform()
                return
            }

            // ProjectionTransform(_ m: CGAffineTransform)
            if args.count == 1, let firstArg = args.first, firstArg.label == nil,
               let transform = CGAffineTransform(syntax: firstArg.expression) {
                self = ProjectionTransform(transform)
                return
            }

            // ProjectionTransform(_ m: CATransform3D)
            // Note: CATransform3D parsing would be complex, but CGAffineTransform covers most use cases
        }

        // Handle .identity member access
        if case .member(_, "identity") = syntax {
            self = ProjectionTransform()
            return
        }

        return nil
    }
}
