import Foundation

/// Cell widths that match the web client (`width()` in grid.mjs): emoji presentation is 2, combining marks 0, otherwise East Asian Width.
enum CellWidth {
    static func of(_ character: Character) -> Int {
        let scalars = character.unicodeScalars
        if scalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) { return 2 }
        if scalars.allSatisfy(isMark) { return 0 }
        return isWide(scalars.first!.value) ? 2 : 1
    }

    static func of(_ text: String) -> Int { text.reduce(0) { $0 + of($1) } }

    private static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    static func isWide(_ codePoint: UInt32) -> Bool {
        var low = 0, high = wideRanges.count - 1
        while low <= high {
            let mid = (low + high) / 2, range = wideRanges[mid]
            if codePoint < range.lowerBound { high = mid - 1 }
            else if codePoint > range.upperBound { low = mid + 1 }
            else { return true }
        }
        return false
    }
}
