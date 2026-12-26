// Loom/Text.swift
// Texts, their fonts and their sizes.

import FontCore
public import FontLayout
import FontShaper

/// Which font a text is in.
public struct Typeface: Hashable, Sendable {
    /// What kind of letters it has. The platform chooses the font.
    public enum Family: UInt8, Sendable { case system, monospaced, serif }
    public var family: Family, weight: UInt16, isItalic: Bool
    public init(_ family: Family = .system, weight: UInt16 = 400, isItalic: Bool = false) {
        self.family = family; self.weight = weight; self.isItalic = isItalic
    }
}

/// How a text is written.
public struct TextLook: Hashable, Sendable {
    public var face: Typeface
    public var size: Float
    /// The theme's, if it is `nil`.
    public var color: Color?
    public var isSecondary = false
    public var alignment = TextAlignment.start
    /// 0 is as many as it takes. The last one ends with an ellipsis if there is more.
    public var lines = 0
    /// Whether all digits are as wide as each other, so that numbers don't jump when they change and line up below each other.
    public var isTabular = false
    /// How high a line is, as a multiple of the size. 0 is what the font says.
    public var leading: Float = 0

    public init(_ size: Float, _ face: Typeface = Typeface()) { self.size = size; self.face = face }
    public static let body = TextLook(13), caption = TextLook(11), heading = TextLook(15, Typeface(weight: 600))
    public static let title = TextLook(24, Typeface(weight: 700)), code = TextLook(12, Typeface(.monospaced)).leading(1.45)

    private func with(_ change: (inout TextLook) -> Void) -> TextLook { var l = self; change(&l); return l }
    public func color(_ c: Color?) -> TextLook { with { $0.color = c } }
    public var secondary: TextLook { with { $0.isSecondary = true } }
    public var bold: TextLook { with { $0.face.weight = 600 } }
    public var italic: TextLook { with { $0.face.isItalic = true } }
    public func size(_ v: Float) -> TextLook { with { $0.size = v } }
    public func aligned(_ a: TextAlignment) -> TextLook { with { $0.alignment = a } }
    /// With digits that are all as wide as each other.
    public var tabular: TextLook { with { $0.isTabular = true } }
    public func lines(_ n: Int) -> TextLook { with { $0.lines = n } }
    public func leading(_ times: Float) -> TextLook { with { $0.leading = times } }
    /// The look of a part of a text that looks like this one.
    func with(_ t: RichText.Traits) -> TextLook {
        with { l in
            if t.contains(.bold) { l.face.weight = max(l.face.weight + 200, 650) }
            if t.contains(.italic) { l.face.isItalic.toggle() }
            // Letters of the same width look larger than others.
            if t.contains(.code), l.face.family != .monospaced { l.face.family = .monospaced; l.size *= 0.92 }
        }
    }

    /// Whether it stands out so much that it is the name of what follows.
    var isHeading: Bool { size >= 15 || face.weight >= 600 && size > 13 }
    /// Whether it is set the same, whatever its colour.
    func isSet(like o: TextLook) -> Bool { face == o.face && size == o.size && alignment == o.alignment && lines == o.lines && isTabular == o.isTabular && leading == o.leading }
}

/// A text in the tree.
struct TextBlock {
    var string: String
    var look: TextLook
    var language: LanguageTag
    var spans: TextSpans
    var layout: TextLayout
    var least: Float, natural: Float
    /// The width it was broken for.
    var fitted = Float.infinity
}

/// Sets texts, and remembers the styles that are in use.
struct TextSetter: ~Copyable {
    var shaper = TextShaper()
    let fonts: (Typeface) -> FontCascade
    private var styles: [(look: TextLook, language: LanguageTag, style: TextStyle)] = []
    var language = LanguageTag.none

    init(fonts: @escaping (Typeface) -> FontCascade) { self.fonts = fonts }

    mutating func style(_ look: TextLook) -> TextStyle {
        for s in styles where s.look.size == look.size && s.look.face == look.face && s.look.isTabular == look.isTabular && s.look.leading == look.leading && s.language == language {
            return s.style
        }
        var s = TextStyle(fonts(look.face), size: look.size)
        s.language = language
        if look.isTabular { s.features.append(FontFeature("tnum")) }
        if look.leading > 0 { s.lineHeight = .fixed((look.size * look.leading).rounded()) }
        if styles.count > 64 { styles.removeAll() }
        styles.append((look, language, s))
        return s
    }

    mutating func block(_ string: String, _ look: TextLook, _ spans: TextSpans) -> TextBlock {
        var paragraph = ParagraphStyle(look.alignment), options = LayoutOptions()
        if look.lines > 0 { options.maximumLines = look.lines; options.truncation = .end; paragraph.breaksLongWords = look.lines > 1 }
        // Only in large letters can anybody see that an edge isn't straight.
        if look.size >= 20 { paragraph.opticalEdges = .all }
        var text = StyledText(string, style(look), paragraph: paragraph)
        for (i, p) in spans.parts.enumerated() {
            var s = style(look.with(p.span.traits))
            s.tag = i + 1
            s.lineHeight = text.style(at: 0).lineHeight
            if p.span.traits.contains(.code), look.face.family != .monospaced { s.padding = InlinePadding(start: 3, end: 3) }
            text.restyle(p.range) { $0 = s }
        }
        var layout = TextLayout(text, width: .infinity, options: options, shaper: &shaper)
        let w = layout.naturalWidths(shaper: &shaper)
        // A little more, so that rounding never breaks a line.
        let natural = (w.maximum * 4 + 0.5).rounded(.up) / 4
        return TextBlock(string: string, look: look, language: language, spans: spans, layout: layout, least: look.lines == 1 ? 0 : min(w.minimum, natural), natural: natural)
    }

    /// Breaks a text into lines for a width. Returns its height and where its first line is, or `nil` if there is no text.
    mutating func fit(_ block: inout TextBlock?, width: Float) -> (height: Float, baseline: Float)? {
        guard let fitted = block?.fitted else { return nil }
        if fitted != width { block?.layout.resize(to: width, shaper: &shaper); block?.fitted = width }
        return block.map { (Float($0.layout.height).rounded(.up), $0.layout.lines.first.map { Float($0.baseline) } ?? 0) }
    }
}

extension UI {
    /// How wide a text would be in one line, in points.
    package mutating func width(of text: String, _ look: TextLook) -> Float { setter.block(text, look, TextSpans()).natural }
}
