// LoomApple/Fonts.swift
// The system's fonts.

import FontBuilding
package import FontLayout
import FontSystem
package import Loom

/// The fonts for a text, the first one that has a letter first.
nonisolated package func systemFonts(_ t: Typeface) -> FontCascade {
    let names = switch t.family {
    case .system: ["SF Pro", "Helvetica Neue"]
    case .monospaced: ["SF Mono", "Menlo"]
    case .serif: ["New York", "Times New Roman"]
    }
    guard var c = SystemFonts.shared.cascade(names, FontQuery(weight: Float(t.weight), isItalic: t.isItalic)) else {
        fatalError("This system has no fonts")
    }
    c.sizing = .matched
    // Lines that are drawn with letters meet, also where the lines of a text are farther from each other than the font wants.
    if t.family == .monospaced { c.cells = LetterCell(c.fonts[0], leading: TextLook.code.leading).flatMap { try? TextFont(data: FontDesign.cells($0).build()) } }
    return c
}

nonisolated extension LetterCell {
    /// The cell of a font, or `nil` if its letters aren't all as wide as each other.
    /// - Parameter leading: How far lines are apart, as a multiple of the size.
    init?(_ font: TextFont, leading: Float) {
        let m = font.metrics, zero = font.glyph(for: 0x30)
        guard zero != 0, m.isFixedPitch else { return nil }
        let extra = (leading * m.unitsPerEm - m.ascender + m.descender) / 2
        self.init(
            width: Float(font.shaping.horizontalAdvance(of: zero)), ascent: m.ascender + extra, descent: extra - m.descender,
            stroke: m.unitsPerEm * 0.075, unitsPerEm: Int(m.unitsPerEm))
    }
}
