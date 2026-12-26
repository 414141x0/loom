// LoomDocuments/Reader.swift
// From lines of Markdown to blocks.

import Loom

/// Reads a document line by line. It is a value, so that it can go back to where it was when more of a text comes.
struct BlockReader {
    /// Whether the text may go on after the last line, so that this one can still become something else.
    var isOpen = false
    private(set) var blocks: [Block] = []

    /// How far lines of the lists around are indented.
    private var lists: [(indent: Int, content: Int, number: Int?)] = []
    private var quotes = 0
    /// What the last line belongs to, as it was written.
    private var kind = Kind.nothing, lines: [[UInt8]] = [], block = Block(id: 0)
    private enum Kind { case nothing, paragraph, table, fence(UInt8, Int, indent: Int), indented }
    /// Whether there was an empty line before this one, and whether one of these lists has some between its items.
    private var isAfterGap = false
    /// More lines of code than this are in blocks of their own: those who are out of sight cost nothing then.
    static let codeLines = 40

    init() {}

    /// Whether the last block can't change any more, whatever comes.
    var isSettled: Bool {
        switch kind { case .nothing: block.marker == nil; case .fence: block.continues && lines.isEmpty; default: false }
    }
    /// Whether the last block ends if the next line doesn't belong to it.
    var isWriting: Bool { switch kind { case .paragraph, .table: true; default: false } }
    /// Forgets blocks that somebody else keeps.
    mutating func forget() { blocks = [] }

    // MARK: - Lines

    mutating func read(_ line: ArraySlice<UInt8>) {
        var s = line, indent = 0
        if s.last == 13 { s = s.dropLast() }
        /// Takes white space away and counts how wide it is.
        func skip() { while let c = s.first, c == 32 || c == 9 { indent += c == 9 ? 4 - indent % 4 : 1; s = s.dropFirst() } }
        // Quotes.
        var depth = 0
        while true {
            let before = (s, indent)
            skip()
            if indent - before.1 < 4 + (depth == 0 ? lists.last?.content ?? 0 : 0), s.first == UInt8(ascii: ">") { s = s.dropFirst(); depth += 1; if s.first == 32 { s = s.dropFirst() }; indent = 0; continue }
            (s, indent) = before
            break
        }
        let raw = s
        skip()
        let isEmpty = s.isEmpty
        if case .fence(let sign, let count, let left) = kind {
            if depth < quotes { end() } else {
                let n = Self.run(s, sign)
                if n >= count, s.dropFirst(n).allSatisfy({ $0 <= 32 }) { end(); return }
                // The end of it is just being written.
                if isOpen, n > 0, n == s.count { return }
                return addCode(Self.unindented(raw, left))
            }
        }
        if case .indented = kind {
            let left = (lists.last?.content ?? 0) + 4
            if isEmpty || indent >= left { return addCode(Self.unindented(raw, left)) }
            end()
        }
        if isEmpty {
            if case .nothing = kind, block.marker != nil {} else { end() }; isAfterGap = true
            if depth < quotes { quotes = depth }
            return
        }
        var isLazy = false
        if depth < quotes || (depth > quotes) {
            // A line that goes on with a paragraph may leave out what is before it.
            if depth < quotes, case .paragraph = kind, !startsBlock(s) { isLazy = true } else { end(); quotes = depth; lists = [] }
        }
        // Lists that this line isn't in any more.
        while let l = lists.last, indent < l.content, !isLazy {
            if Self.marker(s) != nil, indent >= l.indent - 1 { break }
            if case .paragraph = kind, !startsBlock(s) { isLazy = true; break }
            end(); lists.removeLast()
        }
        // `* * *` is a line and no list.
        if !isLazy, indent - (lists.last?.content ?? 0) < 4, let m = Self.marker(s), canBegin(m), !Self.isRule(s) { return beginItem(m, s, indent) }
        let own = indent - (lists.last?.content ?? 0)
        if case .paragraph = kind {
            if let l = level(s) { return endHeading(l) }
            if lines.count == 1, own < 4, let sides = Self.sides(s), Self.cells(lines[0]).count == sides.count { kind = .table; block.kind = .table([], sides: sides); lines.append(Array(s)); return }
            if !startsBlock(s) { return lines.append(Array(raw)) }
        }
        if case .table = kind { if s.contains(UInt8(ascii: "|")) { return lines.append(Array(s)) }; end() }
        if own >= 4, !isParagraph { begin(.indented); block.kind = .code(language: ""); return addCode(Self.unindented(raw, (lists.last?.content ?? 0) + 4)) }
        let hashes = Self.run(s, UInt8(ascii: "#"))
        if hashes > 0, hashes <= 6, s.count == hashes || s[s.startIndex + hashes] <= 32 {
            begin(.paragraph)
            block.kind = .heading(hashes)
            var t = s.dropFirst(hashes)
            while let c = t.last, c <= 32 || c == UInt8(ascii: "#") && t.count > 1 { t = t.dropLast() }
            lines = [Array(t)]
            // Without words, it isn't there yet.
            if isOpen, t.isEmpty { kind = .nothing; block = Block(id: 0) } else { end() }
            return
        }
        for sign in [UInt8(ascii: "`"), UInt8(ascii: "~")] {
            let n = Self.run(s, sign), info = s.dropFirst(n)
            guard n >= 3, sign == UInt8(ascii: "~") || !info.contains(sign) else { continue }
            begin(.fence(sign, n, indent: indent))
            let name = info.drop { $0 <= 32 }.prefix { $0 > 32 && $0 != UInt8(ascii: "{") && $0 != UInt8(ascii: ",") }
            block.kind = .code(language: String(decoding: name, as: UTF8.self))
            return
        }
        if Self.isRule(s) { begin(.paragraph); block.kind = .rule; lines = []; return end() }
        begin(.paragraph)
        lines = [Array(raw)]
    }
    private var isParagraph: Bool { if case .paragraph = kind { true } else { false } }

    /// Ends what is still open. To be called after the last line.
    mutating func finish() { end() }

    // MARK: - Blocks

    private mutating func begin(_ k: Kind) {
        // An item in which there was nothing yet begins with it.
        let isItem = if case .nothing = kind { block.marker != nil } else { false }
        if !isItem { end(); block.isTight = !isAfterGap && !lists.isEmpty }
        kind = k; lines = []
        block.quotes = quotes; block.depth = lists.count
        isAfterGap = false
    }
    /// Adds the block that is open to those that are done.
    private mutating func end() {
        let was = kind
        kind = .nothing
        switch was {
        case .nothing:
            // An item in which there is nothing yet.
            if block.marker == nil { return }
            block.quotes = quotes; block.depth = lists.count
            if isOpen { block = Block(id: 0); return }
        case .paragraph where isOpen && isTableToBe: block.kind = .table([Self.cells(lines[0]).map { InlineReader.read($0, isOpen: true) }], sides: Self.cells(lines[0]).map { _ in .start })
        case .paragraph: if block.kind != .rule { block.text = text(lines) }
        case .table:
            if case .table(_, let sides) = block.kind {
                let rows = lines.enumerated().filter { $0.offset != 1 }.map { Self.cells($0.element).map { InlineReader.read($0, isOpen: isOpen) } }
                let n = max(sides.count, rows.first?.count ?? 0)
                block.kind = .table(rows.map { r in (0..<n).map { $0 < r.count ? r[$0] : RichText() } }, sides: (0..<n).map { $0 < sides.count ? sides[$0] : .start })
            }
        case .fence, .indented:
            // Empty lines at the end of indented code aren't a part of it.
            if case .indented = was { while lines.last?.isEmpty == true { lines.removeLast() } }
            block.text = RichText(String(decoding: Array(lines.joined(separator: [10])), as: UTF8.self))
            if block.continues, lines.isEmpty { block = Block(id: 0); return }
        }
        blocks.append(block)
        block = Block(id: 0); lines = []
    }
    /// Whether what looks like a line of text is the head of a table, the rest of which is still to come.
    private var isTableToBe: Bool {
        guard block.kind == .paragraph, let head = lines.first?.drop(while: { $0 <= 32 }), head.first == UInt8(ascii: "|") else { return false }
        return lines.count == 1 || lines.count == 2 && lines[1].allSatisfy { $0 <= 32 || $0 == UInt8(ascii: "|") || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: ":") }
    }
    private mutating func addCode(_ line: ArraySlice<UInt8>) {
        lines.append(Array(line))
        guard lines.count >= Self.codeLines else { return }
        let was = kind, language = block.kind, quotes = block.quotes, depth = block.depth
        end()
        kind = was
        block.kind = language; block.quotes = quotes; block.depth = depth; block.continues = true; block.isTight = true
    }
    /// The lines of a paragraph as one text.
    private func text(_ lines: [[UInt8]]) -> RichText {
        var all: [UInt8] = []
        for (i, l) in lines.enumerated() {
            var t = l.drop { $0 == 32 || $0 == 9 }
            let spaces = t.reversed().prefix { $0 == 32 }.count
            t = t.dropLast(spaces)
            if i + 1 == lines.count, isOpen {
                // Signs that stand alone at the end of what is there would be gone with the next letter.
                if lines.count > 1, t.allSatisfy({ $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "=") || $0 == UInt8(ascii: "*") || $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: "#") }) { if all.last == 32 || all.last == 10 { all.removeLast() }; break }
            }
            all += t
            // Two spaces at the end of a line end it.
            if i + 1 < lines.count { all.append(spaces >= 2 ? 10 : 32) }
        }
        return InlineReader.read(all, isOpen: isOpen)
    }

    private mutating func beginItem(_ m: Marking, _ s: ArraySlice<UInt8>, _ indent: Int) {
        let gap = isAfterGap
        end()
        // Next to the item before, or deeper.
        while let l = lists.last, indent < l.indent { lists.removeLast() }
        let isNext = lists.last.map { indent < $0.content } ?? false
        var number = m.number
        if isNext { number = lists.removeLast().number.map { $0 + 1 } ?? m.number }
        var rest = s.dropFirst(m.length), spaces = 0
        while let c = rest.first, c == 32 || c == 9, spaces < 4 { spaces += 1; rest = rest.dropFirst() }
        lists.append((indent, indent + m.length + max(spaces, 1), m.number == nil ? nil : number))
        block.marker = m.number == nil ? .bullet : .number(number ?? 1)
        block.isTight = (isNext || lists.count > 1) && !gap
        isAfterGap = false
        // `[x] done`
        if rest.count >= 3, rest.first == UInt8(ascii: "["), rest[rest.startIndex + 2] == UInt8(ascii: "]"), rest.count == 3 || rest[rest.startIndex + 3] == 32 {
            let c = rest[rest.startIndex + 1]
            if c == 32 || c | 32 == UInt8(ascii: "x") { block.marker = .task(isDone: c != 32); rest = rest.dropFirst(4) }
        }
        guard !rest.isEmpty else { return }
        // What the item begins with can be anything, but is mostly a text.
        let marker = block.marker, tight = block.isTight, line = [UInt8](repeating: 32, count: lists[lists.count - 1].content) + rest
        block = Block(id: 0)
        let known = blocks.count
        read(line[...])
        if blocks.count > known { blocks[known].marker = blocks[known].marker ?? marker; blocks[known].isTight = tight } else if block.marker == nil { block.marker = marker; block.isTight = tight }
    }
    private mutating func endHeading(_ level: Int) { block.kind = .heading(level); end() }
    /// Whether the line makes the paragraph before it a heading.
    private func level(_ s: ArraySlice<UInt8>) -> Int? {
        guard let c = s.first, c == UInt8(ascii: "=") || c == UInt8(ascii: "-") else { return nil }
        let n = Self.run(s, c)
        // One or two could still become an item of a list.
        return n >= (c == UInt8(ascii: "-") ? 3 : 2) && s.dropFirst(n).allSatisfy { $0 <= 32 } ? c == UInt8(ascii: "=") ? 1 : 2 : nil
    }

    // MARK: - What a line is

    private struct Marking { var length: Int, number: Int? }
    private static func run(_ s: ArraySlice<UInt8>, _ c: UInt8) -> Int { s.prefix { $0 == c }.count }
    private static func marker(_ s: ArraySlice<UInt8>) -> Marking? {
        guard let c = s.first else { return nil }
        func ends(_ n: Int) -> Bool { s.count == n || s[s.startIndex + n] == 32 || s[s.startIndex + n] == 9 }
        if c == UInt8(ascii: "-") || c == UInt8(ascii: "*") || c == UInt8(ascii: "+") { return ends(1) ? Marking(length: 1, number: nil) : nil }
        let digits = s.prefix { $0 >= 48 && $0 < 58 }
        guard !digits.isEmpty, digits.count < 10, s.count > digits.count else { return nil }
        let sign = s[s.startIndex + digits.count]
        guard sign == UInt8(ascii: ".") || sign == UInt8(ascii: ")"), ends(digits.count + 1) else { return nil }
        return Marking(length: digits.count + 1, number: digits.reduce(0) { $0 * 10 + Int($1 - 48) })
    }
    /// Whether an item can begin here. In the middle of a paragraph, a number or a sign may only be that.
    private func canBegin(_ m: Marking) -> Bool { !isParagraph || !lists.isEmpty || m.number == nil || m.number == 1 }
    private static func isRule(_ s: ArraySlice<UInt8>) -> Bool {
        guard let c = s.first, c == UInt8(ascii: "-") || c == UInt8(ascii: "*") || c == UInt8(ascii: "_") else { return false }
        return s.allSatisfy { $0 == c || $0 <= 32 } && s.count { $0 == c } >= 3
    }
    /// Whether a line can't be a part of the paragraph before it.
    private func startsBlock(_ s: ArraySlice<UInt8>) -> Bool {
        let hashes = Self.run(s, UInt8(ascii: "#"))
        if hashes > 0, hashes <= 6, s.count > hashes, s[s.startIndex + hashes] <= 32 { return true }
        if Self.run(s, UInt8(ascii: "`")) >= 3 || Self.run(s, UInt8(ascii: "~")) >= 3 || Self.isRule(s) { return true }
        return Self.marker(s).map { canBegin($0) && s.count > $0.length } ?? false
    }
    /// Where the columns of a table stand, if this is the line that says so.
    private static func sides(_ s: ArraySlice<UInt8>) -> [Block.Side]? {
        guard s.contains(UInt8(ascii: "-")), s.contains(UInt8(ascii: "|")), s.allSatisfy({ $0 <= 32 || $0 == UInt8(ascii: "|") || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: ":") }) else { return nil }
        return cells(Array(s)).map { c in
            let isStart = c.first == UInt8(ascii: ":"), isEnd = c.last == UInt8(ascii: ":")
            return isEnd ? isStart ? .center : .end : .start
        }
    }
    private static func cells(_ line: [UInt8]) -> [[UInt8]] {
        var all: [[UInt8]] = [[]], i = 0, isCode = false
        while i < line.count {
            if line[i] == UInt8(ascii: "\\"), i + 1 < line.count, line[i + 1] == UInt8(ascii: "|") { all[all.count - 1].append(line[i + 1]); i += 2; continue }
            if line[i] == UInt8(ascii: "`") { isCode.toggle() }
            if line[i] == UInt8(ascii: "|"), !isCode { all.append([]) } else { all[all.count - 1].append(line[i]) }
            i += 1
        }
        var cells = all.map { c in Array(c.drop { $0 <= 32 }.reversed().drop { $0 <= 32 }.reversed()) }
        if cells.first?.isEmpty == true { cells.removeFirst() }
        if cells.count > 1, cells.last?.isEmpty == true { cells.removeLast() }
        return cells
    }
    /// Without the first spaces, up to a number of them.
    private static func unindented(_ s: ArraySlice<UInt8>, _ n: Int) -> ArraySlice<UInt8> {
        var s = s, i = 0
        while i < n, let c = s.first, c == 32 || c == 9 { i += c == 9 ? 4 - i % 4 : 1; s = s.dropFirst() }
        return s
    }
}
