// LoomDocuments/Inline.swift
// Emphasis, links and code within a paragraph.

import Loom

/// Reads what is within a paragraph.
///
/// Where a text still grows, what has begun and not ended yet counts as if it ended there: words turn bold as they come, instead of showing their
/// asterisks until the last one is there.
struct InlineReader {
    private let s: [UInt8], isOpen: Bool
    private struct Piece { var text: [UInt8] = [], traits: RichText.Traits = [], link: String? }
    /// Signs that may begin or end something, and the piece they are.
    private struct Mark { var piece: Int, sign: UInt8, count: Int, opens: Bool, closes: Bool, isSpent = false }
    private var pieces = [Piece()], marks: [Mark] = [], brackets: [(piece: Int, mark: Int, isPicture: Bool)] = []

    static func read(_ bytes: [UInt8], isOpen: Bool) -> RichText {
        var r = InlineReader(bytes, isOpen)
        return r.read()
    }
    private init(_ bytes: [UInt8], _ isOpen: Bool) { s = bytes; self.isOpen = isOpen }

    private mutating func read() -> RichText {
        var i = 0
        while i < s.count {
            switch s[i] {
            case UInt8(ascii: "\\") where i + 1 < s.count:
                // A line that ends with it ends there.
                if s[i + 1] == 10 { add(10) } else if Self.isSign(s[i + 1]) { add(s[i + 1]) } else { add(s[i]); add(s[i + 1]) }
                i += 2
            case UInt8(ascii: "`"): i = code(at: i)
            case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"): i = mark(at: i)
            case UInt8(ascii: "!") where i + 1 < s.count && s[i + 1] == UInt8(ascii: "["):
                begin(isPicture: true); i += 2
            case UInt8(ascii: "["): begin(isPicture: false); i += 1
            case UInt8(ascii: "]"): i = close(at: i)
            case UInt8(ascii: "<"):
                // An address in brackets, or a sign like any other.
                if let end = s[i...].firstIndex(of: UInt8(ascii: ">")), Self.isAddress(s[(i + 1)..<end]) { link(s[(i + 1)..<end]); i = end + 1 } else { add(s[i]); i += 1 }
            case UInt8(ascii: "h") where i == 0 || !Self.isLetter(s[i - 1]):
                if let end = address(at: i) { link(s[i..<end]); i = end } else { add(s[i]); i += 1 }
            case UInt8(ascii: "&"): i = entity(at: i)
            default: add(s[i]); i += 1
            }
        }
        match(from: 0)
        if isOpen { finish() }
        var out = RichText()
        for p in pieces { out.append(String(decoding: p.text, as: UTF8.self), p.traits, link: p.link) }
        return out
    }

    private mutating func add(_ c: UInt8) { pieces[pieces.count - 1].text.append(c) }
    /// Begins another piece and returns its number.
    @discardableResult private mutating func next(_ p: Piece = Piece()) -> Int { pieces.append(p); return pieces.count - 1 }

    // MARK: - Code and addresses

    private mutating func code(at i: Int) -> Int {
        var a = i
        while a < s.count, s[a] == s[i] { a += 1 }
        let n = a - i
        var b = a
        while b < s.count {
            if s[b] != s[i] { b += 1; continue }
            var e = b
            while e < s.count, s[e] == s[i] { e += 1 }
            if e - b == n { break }
            b = e
        }
        if b >= s.count, !isOpen || a == s.count { if !isOpen { for _ in i..<a { add(s[i]) } }; return a }
        var text = s[a..<b].map { $0 == 10 ? 32 : $0 }
        // One space on both sides is only there to keep signs apart.
        if text.count > 2, text.first == 32, text.last == 32 { text = Array(text.dropFirst().dropLast()) }
        next(Piece(text: text, traits: .code)); next()
        return min(b + n, s.count)
    }
    private static func isAddress(_ s: ArraySlice<UInt8>) -> Bool {
        guard let c = s.firstIndex(of: UInt8(ascii: ":")), c > s.startIndex else { return false }
        return s[..<c].allSatisfy(isLetter) && !s.contains { $0 <= 32 }
    }
    private mutating func link(_ a: ArraySlice<UInt8>) {
        let text = Array(a)
        next(Piece(text: text, link: String(decoding: text, as: UTF8.self))); next()
    }
    /// Where an address ends that is written without anything around it.
    private func address(at i: Int) -> Int? {
        let starts = [Array("https://".utf8), Array("http://".utf8)]
        guard let start = starts.first(where: { s[i...].starts(with: $0) }) else { return nil }
        var e = i, open = 0
        while e < s.count, s[e] > 32, s[e] != UInt8(ascii: "<"), s[e] != UInt8(ascii: "|"), s[e] != UInt8(ascii: "`") {
            if s[e] == UInt8(ascii: "(") { open += 1 }
            if s[e] == UInt8(ascii: ")") { if open == 0 { break }; open -= 1 }
            e += 1
        }
        // What ends the sentence isn't a part of it.
        let ends = Array(".,:;!?'\"*_~]".utf8)
        while e > i, ends.contains(s[e - 1]) { e -= 1 }
        return e > i + start.count ? e : nil
    }
    private mutating func entity(at i: Int) -> Int {
        guard let end = s[i...].prefix(12).firstIndex(of: UInt8(ascii: ";")) else { add(s[i]); return i + 1 }
        let name = String(decoding: s[(i + 1)..<end], as: UTF8.self)
        let known = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "mdash": "—", "ndash": "–", "hellip": "…", "copy": "©", "times": "×", "rarr": "→", "larr": "←"]
        let number = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
        guard let text = known[name] ?? number.flatMap(Unicode.Scalar.init).map({ String(Character($0)) }) else { add(s[i]); return i + 1 }
        for c in text.utf8 { add(c) }
        return end + 1
    }

    // MARK: - Emphasis

    private static func isSpace(_ c: UInt8?) -> Bool { c.map { $0 <= 32 } ?? true }
    private static func isSign(_ c: UInt8) -> Bool { c > 32 && c < 127 && !isLetter(c) }
    private static func isLetter(_ c: UInt8) -> Bool { c >= 128 || c >= 48 && c < 58 || c | 32 >= 97 && c | 32 < 123 }

    private mutating func mark(at i: Int) -> Int {
        var e = i
        while e < s.count, s[e] == s[i] { e += 1 }
        let sign = s[i], before = i > 0 ? s[i - 1] : nil, after = e < s.count ? s[e] : nil
        let isLast = isOpen && e == s.count
        if sign == UInt8(ascii: "~"), e - i != 2 { if isLast, e - i == 1 { return e }; for _ in i..<e { add(sign) }; return e }
        func isSign(_ c: UInt8?) -> Bool { c.map(Self.isSign) ?? false }
        // Next to letters that aren't Latin, quotes and brackets count as letters: in Chinese and Japanese there are no spaces that would say more.
        let isWide = (before ?? 0) >= 128 || (after ?? 0) >= 128
        var opens = !Self.isSpace(after) && (!isSign(after) || Self.isSpace(before) || isSign(before) || isWide)
        var closes = !Self.isSpace(before) && (!isSign(before) || Self.isSpace(after) || isSign(after) || isWide)
        // `snake_case` is one word.
        if sign == UInt8(ascii: "_"), let b = before, let a = after, Self.isLetter(b), Self.isLetter(a) { opens = false; closes = false }
        guard opens || closes || isLast else { for _ in i..<e { add(sign) }; return e }
        // At the end of what is there, nobody knows yet what it will be. It counts if it ends all that has begun.
        if isLast, !closes || (marks.last { $0.sign == sign && $0.opens }?.count ?? .max) > e - i { return e }
        marks.append(Mark(piece: next(Piece(text: Array(s[i..<e]))), sign: sign, count: e - i, opens: opens, closes: closes))
        next()
        return e
    }
    /// Finds pairs among the signs from a number on.
    private mutating func match(from first: Int) {
        var c = first
        while c < marks.count {
            guard marks[c].closes, marks[c].count > 0 else { c += 1; continue }
            var o = c - 1
            while o >= first {
                let a = marks[o], b = marks[c]
                // Three and three are nine: what could be both only goes with what adds up to something else than three.
                let isOdd = (a.closes || b.opens) && (a.count + b.count) % 3 == 0 && !(a.count % 3 == 0 && b.count % 3 == 0)
                if a.sign == b.sign, a.opens, a.count > 0, !isOdd { break }
                o -= 1
            }
            guard o >= first else { c += 1; continue }
            let n = marks[c].sign == UInt8(ascii: "~") ? 2 : min(marks[o].count, marks[c].count, 2)
            apply(marks[c].sign == UInt8(ascii: "~") ? .struck : n == 2 ? .bold : .italic, from: marks[o].piece, to: marks[c].piece)
            // Those between them have no partner any more.
            for k in (o + 1)..<c { marks[k].opens = false; marks[k].closes = false }
            for k in [o, c] { marks[k].count -= n; pieces[marks[k].piece].text.removeLast(n); marks[k].isSpent = true }
            if marks[c].count == 0 { c += 1 }
        }
    }
    private mutating func apply(_ t: RichText.Traits, from a: Int, to b: Int) { for k in (a + 1)..<b { pieces[k].traits.formUnion(t) } }
    /// Ends what has only begun.
    private mutating func finish() {
        for m in marks where m.opens && m.count > 0 && !m.isSpent {
            pieces[m.piece].text = []
            for k in (m.piece + 1)..<pieces.count { pieces[k].traits.formUnion(m.sign == UInt8(ascii: "~") ? .struck : m.count >= 2 ? .bold : .italic) }
        }
        // A link whose address is still coming already looks like one, but doesn't lead anywhere.
        if let b = brackets.last { pieces[b.piece].text = [] }
    }

    // MARK: - Links

    private mutating func begin(isPicture: Bool) {
        brackets.append((next(Piece(text: Array(isPicture ? "![".utf8 : "[".utf8))), marks.count, isPicture))
        next()
    }
    private mutating func close(at i: Int) -> Int {
        guard let b = brackets.popLast() else { add(s[i]); return i + 1 }
        guard i + 1 < s.count, s[i + 1] == UInt8(ascii: "(") else {
            if isOpen, i + 1 == s.count { brackets.append(b); return i + 1 }
            add(s[i]); return i + 1
        }
        var e = i + 2, open = 0, target: [UInt8] = []
        while e < s.count, s[e] <= 32 { e += 1 }
        let isBracketed = e < s.count && s[e] == UInt8(ascii: "<")
        if isBracketed { e += 1 }
        while e < s.count {
            let c = s[e]
            if isBracketed ? c == UInt8(ascii: ">") : c <= 32 || c == UInt8(ascii: ")") && open == 0 { break }
            if c == UInt8(ascii: "(") { open += 1 } else if c == UInt8(ascii: ")") { open -= 1 }
            target.append(c); e += 1
        }
        // A title may come after it. Nobody sees it here.
        var quote: UInt8?
        while e < s.count, quote != nil || s[e] != UInt8(ascii: ")") {
            if s[e] == quote { quote = nil } else if quote == nil, s[e] == UInt8(ascii: "\"") || s[e] == UInt8(ascii: "'") { quote = s[e] }
            e += 1
        }
        if e >= s.count {
            if isOpen { brackets.append(b); return s.count }
            add(s[i]); return i + 1
        }
        match(from: b.mark)
        marks.removeLast(marks.count - b.mark)
        pieces[b.piece].text = []
        let link = String(decoding: target, as: UTF8.self)
        for k in (b.piece + 1)..<pieces.count where pieces[k].link == nil { pieces[k].link = link }
        next()
        return e + 1
    }
}
