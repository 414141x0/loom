// Loom/RichText.swift
// Texts that don't look the same from beginning to end.

import FontLayout
public import LoomFlow
import LoomFoundation
import LoomLayout

/// A text of which parts look different, or lead somewhere.
///
///     var text = RichText("Read the ")
///     text.append("manual", link: "https://example.com/manual")
///     text.append(" first", .bold)
///     ui.text(text)
public struct RichText: Hashable, Sendable, ExpressibleByStringLiteral {
    /// How a part is written, next to what is around it.
    public struct Traits: OptionSet, Hashable, BitwiseCopyable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let bold = Traits(rawValue: 1), italic = Traits(rawValue: 2), underlined = Traits(rawValue: 4), struck = Traits(rawValue: 8)
        /// In letters of the same width, on a ground of its own.
        public static let code = Traits(rawValue: 16)
    }
    /// A part that looks the same, up to where the next one starts.
    public struct Span: Hashable, Sendable {
        /// Counted in UTF-8.
        public internal(set) var start: Int
        public var traits: Traits, color: Color?
        /// Where it leads.
        public var link: String?
        var isPlain: Bool { traits.isEmpty && color == nil && link == nil }
        func isAlike(_ o: Span) -> Bool { traits == o.traits && color == o.color && link == o.link }
    }

    public private(set) var string = ""
    public private(set) var spans: [Span] = []

    public init() {}
    public init(_ string: String, _ traits: Traits = [], color: Color? = nil, link: String? = nil) { append(string, traits, color: color, link: link) }
    public init(stringLiteral s: String) { append(s) }

    public var isEmpty: Bool { string.isEmpty }
    /// How long it is, in UTF-8.
    public var count: Int { string.utf8.count }

    public mutating func append(_ s: String, _ traits: Traits = [], color: Color? = nil, link: String? = nil) {
        if s.isEmpty { return }
        let new = Span(start: count, traits: traits, color: color, link: link)
        if spans.last?.isAlike(new) != true { spans.append(new) }
        string += s
    }
    public mutating func append(_ other: RichText) {
        let start = count
        for var s in other.spans { s.start += start; if spans.last?.isAlike(s) != true { spans.append(s) } }
        string += other.string
    }
    public static func + (a: RichText, b: RichText) -> RichText { var a = a; a.append(b); return a }

    /// Changes how all of it looks.
    public mutating func restyle(_ change: (inout Span) -> Void) { for i in spans.indices { change(&spans[i]) } }
    /// Where a part ends.
    func range(_ i: Int) -> Range<Int> { spans[i].start..<(i + 1 < spans.count ? spans[i + 1].start : count) }
}

/// The parts of a text in the tree, if it has any that look different.
struct TextSpans: Equatable {
    struct Part: Equatable { var range: Range<Int>, span: RichText.Span, color: Color? }
    var parts: [Part] = []

    init() {}
    init(_ t: RichText, _ theme: Theme) {
        if t.spans.allSatisfy({ $0.isPlain }) { return }
        parts = t.spans.indices.map { i in
            let s = t.spans[i]
            return Part(range: t.range(i), span: s, color: s.color ?? (s.link == nil ? nil : theme.accentText))
        }
    }
    /// Whether it is set the same, whatever its colours.
    func isSet(like o: TextSpans) -> Bool {
        parts.count == o.parts.count && zip(parts, o.parts).allSatisfy { a, b in a.range == b.range && a.span.traits == b.span.traits && a.span.link == b.span.link }
    }
    /// Links from beginning to end, also if parts of them look different.
    var links: [(range: Range<Int>, target: String)] {
        var all: [(range: Range<Int>, target: String)] = []
        for p in parts {
            guard let link = p.span.link else { continue }
            if let last = all.last, last.target == link, last.range.upperBound == p.range.lowerBound { all[all.count - 1].range = last.range.lowerBound..<p.range.upperBound }
            else { all.append((p.range, link)) }
        }
        return all
    }
}

extension UI {
    /// A text with parts that look different or lead somewhere.
    ///
    /// Links are elements of their own: they are reached with the keyboard, and agents and VoiceOver find them.
    /// - Parameters:
    ///   - mark: What is copied before it when it is copied together with others, such as the number that stands before it.
    ///   - open: What to do about a link. Without it, whoever has the window opens it.
    public mutating func text(
        _ text: RichText, _ look: TextLook = .body, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column,
        copiedAfter mark: String = "", open: ((String, inout Edit) -> Void)? = nil
    ) {
        let n = element(look.isHeading ? .heading : .text, line, column), spans = TextSpans(text, theme), links = spans.links
        setText(n, text.string, look, links.isEmpty ? style : style.arranged(.leaf), spans)
        describe(n, label: text.string)
        if !mark.isEmpty || tree.marks.has(n) { tree.marks[n] = mark.isEmpty ? nil : mark }
        if links.isEmpty, tree.boxes[n].first < 0 { return }
        let bytes = Array(text.string.utf8)
        fill(n) { ui in
            for (i, l) in links.enumerated() {
                ui.with(Identity(rawValue: UInt64(i))) { ui in
                    ui.link(String(decoding: bytes[l.range], as: UTF8.self), l.target, open)
                }
            }
        }
    }
    private mutating func link(_ label: String, _ target: String, _ open: ((String, inout Edit) -> Void)?) {
        let n = element(.link, #line, #column), services = services
        apply(Style.plain.radius(4), to: n)
        describe(n, label: label, value: target)
        tree.actions[n] = Actions(press: { e in if let open { open(target, &e) } else { services.open(target) } })
        tree.nodes[n].flags.insert(.canFocus)
    }

    /// Puts the links of a text where their letters are.
    mutating func placeLinks(of n: Int32) {
        guard tree.boxes[n].first >= 0, let t = tree.texts[n] else { return }
        let pad = tree.boxes[n].style.padding, corner = SIMD2(tree.boxes[n].isMirrored ? pad.end : pad.start, pad.top)
        var c = tree.boxes[n].first
        for l in t.spans.links where c >= 0 {
            var a = SIMD2<Float>(repeating: .infinity), b = -a
            for r in t.layout.selection(l.range) {
                a = pointwiseMin(a, SIMD2(Float(r.x), Float(r.y))); b = pointwiseMax(b, SIMD2(Float(r.maxX), Float(r.maxY)))
            }
            if a.x < b.x { tree.boxes.setFrame(c, corner + a, b - a) } else { tree.boxes.setFrame(c, corner, .zero) }
            c = tree.boxes[c].next
        }
    }
}

/// What an interface can't do by itself.
public final class Services {
    /// Opens a link.
    public var open: (String) -> Void = { _ in }
    /// Puts a text where other programs can take it from.
    public var copy: (String) -> Void = { _ in }
    /// Gets a text that another program has put there.
    public var paste: () -> String? = { nil }
    /// Finds the words in a text that are spelled wrong, as ranges of its UTF-8, and tells what one of them may have been meant to be.
    public var misspelled: ((String) -> [Range<Int>])?, guesses: (String) -> [String] = { _ in [] }
    public init() {}
}
