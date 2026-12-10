import SwiftUI

public protocol RuntimeViewModifier: ViewModifier {
    static var baseName: String { get }

    init(syntax: ModifierCall) throws
}
