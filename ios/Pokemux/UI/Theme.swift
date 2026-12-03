import SwiftUI

/// The web client's color tokens (`:root` in index.html), unchanged.
enum Theme {
    static let bg = Color(hex: 0x0e1117)
    static let paper = Color(hex: 0x11151c)
    static let raised = Color(hex: 0x1b222d)
    static let chrome = Color(hex: 0x151a23)
    static let ink = Color(hex: 0xe0e6ef)
    static let muted = Color(hex: 0x9aa7b8)
    static let line = Color(hex: 0x2b3544)
    static let blue = Color(hex: 0x80aaff)
    static let action = Color(hex: 0x275fc4)
    static let wash = Color(hex: 0x203453)
    static let green = Color(hex: 0x79d4a0)
    static let amber = Color(hex: 0xf2c078)
    static let red = Color(hex: 0xff8d99)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
