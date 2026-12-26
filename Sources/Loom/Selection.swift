// Loom/Selection.swift
// Choosing texts that can't be changed, across as many of them as there are.

import FontLayout
import LoomFlow
import LoomFoundation
import LoomLayout

/// A place in the texts of a scope. In a list, most of them don't exist, so that it can't be an element.
struct TextPlace: Comparable {
    /// The row, if the scope is a list, and the text in it.
    var row = 0, text = 0, offset = 0
    static func < (a: TextPlace, b: TextPlace) -> Bool { (a.row, a.text, a.offset) < (b.row, b.text, b.offset) }
}

/// What a person has chosen.
struct TextChoice {
    var scope: NodeID
    /// Where it began: a place, or the word or text that was pressed twice or three times.
    var anchor: Range<TextPlace>
    var head: TextPlace
    /// 1 goes by letters, 2 by words, 3 by whole texts.
    var unit: Int

    var range: Range<TextPlace> { min(anchor.lowerBound, head)..<max(anchor.upperBound, head) }
    var isEmpty: Bool { range.isEmpty }
}

extension UI {
    // MARK: - Texts of a scope

    /// Goes over the texts that there are in a scope, in the order in which they are read.
    private func eachText(of scope: Int32, _ body: (TextPlace, Int32) -> Void) {
        if let l = tree.lists[scope] {
            var c = tree.boxes[scope].first
            if c < 0 { return }
            c = tree.boxes[c].first
            for i in l.built where c >= 0 { eachText(in: c, row: i, body); c = tree.boxes[c].next }
        } else { eachText(in: scope, row: 0, body) }
    }
    private func eachText(in n: Int32, row: Int, _ body: (TextPlace, Int32) -> Void) {
        var i = 0, pending = [n]
        while let n = pending.popLast() {
            if tree.texts.has(n) {
                if tree.nodes[n].role == .text || tree.nodes[n].role == .heading { body(TextPlace(row: row, text: i), n); i += 1 }
                continue
            }
            var c = tree.boxes[n].last
            while c >= 0 {
                if tree.nodes[c].flags.isDisjoint(with: [.isOverlay, .isLeaving]), !tree.isAside(c) { pending.append(c) }
                c = tree.boxes[c].previous
            }
        }
    }

    /// The innermost scope at a place that nothing else is over, or -1.
    private func scope(at p: SIMD2<Float>) -> Int32 {
        var n = tree.deepest(at: p) { !$0.scrolls.isEmpty }
        while n >= 0, !tree.scopes.has(n) { n = tree.nodes[n].flags.contains(.isOverlay) ? -1 : tree.boxes[n].parent }
        return n
    }
    /// The text next to a place, and where in it that is.
    private func text(near p: SIMD2<Float>, in scope: Int32) -> (place: TextPlace, node: Int32)? {
        var best: (far: SIMD2<Float>, place: TextPlace, node: Int32)?
        eachText(of: scope) { place, n in
            let f = tree.frame(of: n)
            // What is on the same line is nearer than what is above or below it.
            let far = SIMD2(max(f.y - p.y, p.y - f.y - f.height, 0), max(f.x - p.x, p.x - f.x - f.width, 0))
            if let b = best, (b.far.x, b.far.y) <= (far.x, far.y) { return }
            best = (far, place, n)
        }
        guard var b = best, let t = tree.texts[b.node] else { return nil }
        let f = tree.frame(of: b.node), pad = tree.boxes[b.node].style.padding, x = tree.boxes[b.node].isMirrored ? pad.end : pad.start
        b.place.offset = t.layout.position(atX: Double(p.x - f.x - x), y: Double(p.y - f.y - pad.top)).offset
        return (b.place, b.node)
    }
    /// The letter, word or text at a place.
    private func unit(_ clicks: Int, near p: SIMD2<Float>, in scope: Int32) -> Range<TextPlace>? {
        guard let (at, n) = text(near: p, in: scope), let t = tree.texts[n] else { return nil }
        let r = clicks <= 1 ? at.offset..<at.offset : clicks == 2 ? t.layout.word(at: at.offset) : 0..<t.string.utf8.count
        var a = at, b = at
        a.offset = r.lowerBound; b.offset = r.upperBound
        return a..<b
    }

    // MARK: - Choosing

    /// Begins to choose where the pointer is pressed. Returns whether one can.
    @discardableResult mutating func beginChoice(at p: SIMD2<Float>, clicks: Int, isExtending: Bool) -> Bool {
        let s = scope(at: p)
        guard s >= 0, let r = unit(clicks, near: p, in: s) else { choose(nil); return false }
        if isExtending, var c = choice, c.scope == tree.id(s) { c.head = r.lowerBound; choose(c) }
        else { choose(TextChoice(scope: tree.id(s), anchor: r, head: r.upperBound, unit: clicks)) }
        pointer.isChoosing = true
        return true
    }
    /// Lets the chosen part reach to a place.
    mutating func extendChoice(to p: SIMD2<Float>) {
        guard var c = choice, tree.isAlive(c.scope), let r = unit(c.unit, near: p, in: c.scope.index) else { return }
        c.head = r.lowerBound < c.anchor.lowerBound ? r.lowerBound : r.upperBound
        choose(c)
    }
    /// Goes on beyond the edge while the pointer is held there.
    mutating func scrollWhileChoosing(since before: Double) {
        guard let c = choice, tree.isAlive(c.scope) else { return }
        let n = c.scope.index, f = tree.frame(of: n), p = pointer.last, beyond = p.y < f.y ? p.y - f.y : max(p.y - f.y - f.height, 0)
        if beyond == 0 || tree.boxes[n].style.scrolls.isEmpty { return }
        // The farther out, the faster.
        let speed = Double(max(min(beyond, 80), -80)) * 12
        if tree.scroll(n, to: tree.scroll(of: n) + SIMD2(0, speed * min(time - before, 0.05)), at: time) { extendChoice(to: SIMD2(p.x, max(min(p.y, f.y + f.height - 1), f.y + 1))) }
    }
    var isChoosingOutside: Bool {
        guard pointer.isChoosing, let c = choice, tree.isAlive(c.scope) else { return false }
        let f = tree.frame(of: c.scope.index)
        return pointer.last.y < f.y || pointer.last.y > f.y + f.height
    }
    mutating func choose(_ c: TextChoice?) {
        if c == nil, choice == nil { return }
        choice = c
        showChoice()
    }

    /// Tells the texts that there are which part of them is chosen.
    mutating func showChoice() {
        var old: [Int32] = [], new: [(Int32, Range<Int>)] = []
        for s in tree.chosen.allSlots { old.append(tree.chosen.element(at: s)) }
        if let c = choice, tree.isAlive(c.scope), !c.isEmpty {
            eachText(of: c.scope.index) { at, n in
                let count = tree.texts[n]?.string.utf8.count ?? 0
                if let r = c.range.part(of: at, count: count) { new.append((n, r)) }
            }
        } else if choice.map({ !tree.isAlive($0.scope) }) == true { choice = nil }
        for (n, r) in new {
            old.removeAll { $0 == n }
            if tree.chosen[n] != r { tree.chosen[n] = r; tree.repaint(n) }
        }
        for n in old where n >= 0 { tree.chosen[n] = nil; tree.repaint(n) }
    }

    /// What can be done with chosen texts, and what somebody has wished for.
    enum TextMenu { case closed, open, copy, all }
    mutating func showTextMenu() { let menu = textMenu; edit { $0[menu] = .open } }
    /// Does what was picked from the menu.
    mutating func attendToTextMenu() {
        let menu = textMenu, wish = menu.value
        guard wish == .copy || wish == .all else { return }
        edit { $0[menu] = .closed }
        if wish == .all { selectAllText() } else if let s = selectedText() { services.copy(s); choose(nil) }
    }

    // MARK: - For whoever has the window

    /// The text that a person has chosen, also what of it isn't in sight. `nil` if there is none.
    public mutating func selectedText() -> String? {
        if choice == nil, let n = choosingList { return textOfChosenRows(n) }
        guard let c = choice, tree.isAlive(c.scope), !c.isEmpty else { return nil }
        let r = c.range
        var out = "", last: (place: TextPlace, y: Float)?
        /// Adds what is chosen of the texts of an interface: this one, or one that is made for rows that don't exist.
        func add(_ ui: borrowing UI, _ row: Int, _ n: Int32) {
            ui.eachText(in: n, row: row) { at, n in
                guard let t = ui.tree.texts[n], let part = r.part(of: at, count: t.string.utf8.count) else { return }
                let y = ui.tree.frame(of: n).y
                if let last {
                    // Texts on the same line are cells of a table.
                    out += last.place.row == row && abs(last.y - y) < 2 ? "\t" : "\n"
                }
                last = (at, y)
                let bytes = Array(t.string.utf8)
                // What stands before a text, such as a bullet, goes with it if all of it does and it isn't alone.
                if part.lowerBound == 0, r.lowerBound.row != r.upperBound.row || r.lowerBound.text != r.upperBound.text, let mark = ui.tree.marks[n] { out += mark }
                out += String(decoding: bytes[part], as: UTF8.self)
            }
        }
        guard let l = tree.lists[c.scope.index] else { add(self, 0, c.scope.index); return out }
        for i in r.lowerBound.row...r.upperBound.row where i < l.heights.count {
            let other = aside(), n = other.ui.tree.root, width = tree.boxes[c.scope.index].size.x
            other.ui.fill(n) { ui in ui.with(id: i) { $0.makeRow(i, .width(.fill), l.row) } }
            other.ui.arrange(n, width: width, height: nil)
            add(other.ui, i, n)
        }
        return out
    }
    /// The rows that are chosen, one below the other. What is beside each other in them is separated by tabs.
    private mutating func textOfChosenRows(_ n: Int32) -> String? {
        guard let l = tree.lists[n], let s = l.selection else { return nil }
        var out = ""
        for i in 0..<l.heights.count where s.isChosen(&self, i) {
            let other = aside(), all = other.ui.tree.root
            other.ui.fill(all) { ui in ui.with(id: i) { $0.makeRow(i, .width(.fill), l.row) } }
            other.ui.arrange(all, width: tree.boxes[n].size.x, height: nil)
            var line = ""
            other.ui.eachText(in: all, row: i) { _, t in if let s = other.ui.tree.texts[t]?.string { line += line.isEmpty ? s : "\t" + s } }
            out += out.isEmpty ? line : "\n" + line
        }
        return out.isEmpty ? nil : out
    }
    /// Chooses all texts next to the chosen ones, or else those under the pointer. Returns whether there are any.
    @discardableResult
    public mutating func selectAllText() -> Bool {
        if choice == nil, let n = choosingList { return chooseAllRows(of: n) }
        var s = choice.flatMap { tree.isAlive($0.scope) ? $0.scope.index : nil } ?? scope(at: pointer.last)
        if s < 0 { for slot in tree.scopes.allSlots where s < 0 { let n = tree.scopes.element(at: slot); if n >= 0, tree.isShown(n) { s = n } } }
        if s < 0 { return false }
        let end = TextPlace(row: tree.lists[s].map { $0.heights.count } ?? 1)
        choose(TextChoice(scope: tree.id(s), anchor: TextPlace()..<TextPlace(), head: end, unit: 1))
        return true
    }
    public var hasSelectedText: Bool { choice.map { !$0.isEmpty } ?? false }

    /// What a pointer should look like where it is now.
    public enum PointerShape: Sendable { case arrow, text, link }
    public var pointerShape: PointerShape {
        if pointer.isChoosing { return .text }
        let p = pointer.last, n = target(at: p)
        if n >= 0 { return tree.fields.has(n) ? .text : tree.nodes[n].role == .link ? .link : .arrow }
        let d = tree.deepest(at: p)
        return d >= 0 && tree.texts.has(d) && scope(at: p) >= 0 ? .text : .arrow
    }
}

extension Range<TextPlace> {
    /// What of a text is in it, or `nil` if nothing is.
    fileprivate func part(of text: TextPlace, count: Int) -> Range<Int>? {
        let key = (text.row, text.text), low = (lowerBound.row, lowerBound.text), high = (upperBound.row, upperBound.text)
        if key < low || key > high { return nil }
        let a = key == low ? Swift.min(lowerBound.offset, count) : 0, b = key == high ? Swift.min(upperBound.offset, count) : count
        return a < b ? a..<b : nil
    }
}
