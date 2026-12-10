//
//  ProjectionTransform.swift
//  FyreSwiftUI
//

import SwiftUI

extension ProjectionTransform: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle ProjectionTransform(...) / .init(...) constructor calls
        if case .call(let functionCall) = syntax,
           functionCall.isInitializerCall(for: "ProjectionTransform") {
            let args = functionCall.arguments

            // ProjectionTransform() - identity
            if args.isEmpty {
                self = ProjectionTransform()
                return
            }

            // ProjectionTransform(_ m: CGAffineTransform)
            if args.count == 1,
               let firstArg = functionCall.unlabeledArgument(at: 0),
               let transform = CGAffineTransform(syntax: firstArg.expression) {
                self = ProjectionTransform(transform)
                return
            }

            // ProjectionTransform(_ m: CATransform3D)
            // Note: CATransform3D parsing would be complex, but CGAffineTransform covers most use cases
            return nil
        }

        // Handle .identity / ProjectionTransform.identity member access
        if syntax.memberName(allowingBase: "ProjectionTransform") == "identity" {
            self = ProjectionTransform()
            return
        }

        return nil
    }
}
