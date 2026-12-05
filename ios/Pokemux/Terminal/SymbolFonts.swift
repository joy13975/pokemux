import CoreText
import UIKit

/// The web client's symbol faces (index.html `@font-face`, grid.mjs glyph rule): a grapheme that does not ask for emoji presentation is
/// drawn with PokemuxPowerline, PokemuxNerd, PokemuxMarks, PokemuxSymbols, then the terminal font, so Claude Code's ⏺ and spinner
/// glyphs stay text instead of becoming color emoji. scripts/sync-fonts.sh copies the faces from the web client.
enum SymbolFonts {
    static let faceNames = ["PokemuxPowerline", "PokemuxNerd", "PokemuxMarks", "PokemuxSymbols"]

    /// Text presentation (U+FE0E), or neither an emoji-presentation scalar nor U+FE0F.
    static func usesBundledFaces(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        return scalars.contains { $0.value == 0xFE0E } || !scalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
    }

    /// Registers the bundled faces once per process; a missing or broken file stops the app, since every symbol would draw wrong.
    static let registered: Void = {
        for name in faceNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") ?? Bundle.main.url(forResource: name, withExtension: "otf")
            else { fatalError("\(name) is missing from the app bundle; run scripts/sync-fonts.sh") }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                let failure = error!.takeRetainedValue()
                guard CFErrorGetCode(failure) == CTFontManagerError.alreadyRegistered.rawValue else { fatalError("Could not register \(name): \(failure)") }
            }
        }
    }()

    /// The face stack in front of `terminal` (which then falls back as the system does).
    static func font(over terminal: UIFont) -> UIFont {
        _ = registered
        let cascade = (faceNames.dropFirst().map { UIFontDescriptor(name: $0, size: terminal.pointSize) } + [terminal.fontDescriptor])
        let descriptor = UIFontDescriptor(name: faceNames[0], size: terminal.pointSize).addingAttributes([.cascadeList: cascade])
        return UIFont(descriptor: descriptor, size: terminal.pointSize)
    }
}
