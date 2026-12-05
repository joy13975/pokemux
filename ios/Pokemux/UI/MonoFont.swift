import SwiftUI
import UIKit

/// The web client's `--mono` is the generic `monospace`, which iOS Safari draws as Menlo (measured in the simulator's Safari: dotted zero,
/// 0.602 em advance). Every monospaced text in the app uses it, so the terminal, the keys and the Scratchpad look like the web's.
enum MonoFont {
    static func regular(_ size: CGFloat) -> UIFont { font("Menlo-Regular", size) }
    static func bold(_ size: CGFloat) -> UIFont { font("Menlo-Bold", size) }

    private static func font(_ name: String, _ size: CGFloat) -> UIFont {
        guard let font = UIFont(name: name, size: size) else { fatalError("The system font \(name) is missing") }
        return font
    }
}

extension Font {
    static func mono(_ size: CGFloat) -> Font { .custom("Menlo-Regular", fixedSize: size) }
}
