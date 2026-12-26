// Loom/RowChoice.swift
// Choosing rows of a list, with a pointer, with keys, and by writing how they begin.

import FontLayout
public import LoomFlow
import LoomFoundation
import LoomLayout

/// Lets rows of a list be chosen. The program keeps which ones are, and hears what a person wants to change about that.
///
/// A click chooses a row, with the command key one more, with the shift key all up to there. The arrows go on from the last one, with the shift key they
/// take in what is between. Who writes the beginning of a name gets there. Escape chooses nothing.
public struct RowSelection {
    public enum Change: Equatable, Sendable {
        case nothing, all, only(Int)
        /// Adds a row, or takes it out.
        case toggle(Int)
        /// These, and no others.
        case range(ClosedRange<Int>)
    }
    let isChosen: (inout UI, Int) -> Bool, change: (Change, inout Edit) -> Void
    let isSingle: Bool, name: ((Int) -> String)?, open: ((Int, inout Edit) -> Void)?
    /// - Parameters:
    ///   - isChosen: Whether a row is. It reads that from a cell of the interface it is given.
    ///   - isSingle: Whether there is never more than one.
    ///   - name: What somebody writes to get to a row.
    ///   - open: What a double click does, and the enter key.
    ///   - change: Is told what to choose.
    public init(
        isChosen: @escaping (inout UI, Int) -> Bool, isSingle: Bool = false, name: ((Int) -> String)? = nil, open: ((Int, inout Edit) -> Void)? = nil,
        change: @escaping (Change, inout Edit) -> Void
    ) {
        self.isChosen = isChosen; self.isSingle = isSingle; self.name = name; self.open = open; self.change = change
    }
}
/// Where somebody is in choosing.
struct RowCursor {
    /// Where it began, and where it is.
    var anchor = 0, head = -1
    /// What was written so far, and when.
    var written = "", since = -10.0
}

extension UI {
    /// The row at a place, of a list whose rows can be chosen.
    func choosableRow(at p: SIMD2<Float>) -> (list: Int32, row: Int)? {
        var n = tree.deepest(at: p) { !$0.scrolls.isEmpty }
        while n >= 0, tree.lists[n] == nil { n = tree.nodes[n].flags.contains(.isOverlay) ? -1 : tree.boxes[n].parent }
        guard n >= 0, let l = tree.lists[n], l.selection != nil, l.heights.count > 0 else { return nil }
        let y = Double(p.y - tree.frame(of: n).y - tree.boxes[n].style.padding.top) + tree.scroll(of: n).y
        return y >= 0 && y < l.heights.total ? (n, l.heights.row(at: y)) : nil
    }
    /// Chooses what was pressed. Returns whether that is something else than before.
    mutating func chooseRow(_ i: Int, of n: Int32, _ m: Modifiers = [], clicks: Int = 1) {
        guard let s = tree.lists[n]?.selection else { return }
        if clicks == 2, let open = s.open { return edit { open(i, &$0) } }
        let old = tree.lists[n]?.cursor ?? RowCursor()
        let change: RowSelection.Change = if s.isSingle { .only(i) } else if m.contains(.shift), old.head >= 0 { .range(min(old.anchor, i)...max(old.anchor, i)) }
            else if m.contains(.command) { .toggle(i) } else { .only(i) }
        tree.lists[n]?.cursor.head = i
        if case .range = change {} else { tree.lists[n]?.cursor.anchor = i }
        edit { s.change(change, &$0) }
    }

    /// Does what a key does in a list. Returns whether it did something.
    mutating func keyInList(_ k: KeyChord, _ n: Int32) -> Bool {
        guard let l = tree.lists[n], let s = l.selection, l.heights.count > 0 else { return false }
        let last = l.heights.count - 1, head = min(l.cursor.head, last)
        func go(_ ui: inout UI, _ i: Int) -> Bool {
            let i = min(max(i, 0), last)
            ui.chooseRow(i, of: n, k.modifiers.intersection(.shift))
            ui.show(row: i, of: n); ui.tree.lists[n]?.wanted = nil
            return true
        }
        let page = max(Int(tree.boxes[n].size.y / max(l.heights[max(head, 0)], 1)) - 1, 1)
        switch k.key {
        case .down where k.modifiers.contains(.command), .end: return go(&self, last)
        case .up where k.modifiers.contains(.command), .home: return go(&self, 0)
        case .down: return go(&self, head + 1)
        case .up: return go(&self, head < 0 ? last : head - 1)
        case .pageDown: return go(&self, head + page)
        case .pageUp: return go(&self, head - page)
        case .escape: edit { s.change(.nothing, &$0) }; tree.lists[n]?.cursor = RowCursor(); return true
        case .enter:
            guard let open = s.open, head >= 0 else { return false }
            edit { open(head, &$0) }
            return true
        case .character(0x61) where k.modifiers == .command: return chooseAllRows(of: n)
        case .character, .space:
            guard k.modifiers.isSubset(of: .shift), let name = s.name else { return false }
            var c = l.cursor
            if time - c.since > 1 { c.written = "" }
            if k.key == .space, c.written.isEmpty { return false }
            if case .character(let v) = k.key, let u = Unicode.Scalar(v) { c.written.append(Character(u)) } else { c.written.append(" ") }
            c.since = time
            tree.lists[n]?.cursor = c
            // The same letter again and again goes from one to the next.
            let first = c.written.first, isOne = c.written.allSatisfy { $0 == first }, wanted = (isOne ? String(c.written.prefix(1)) : c.written).lowercased()
            let from = isOne ? head + 1 : max(head, 0)
            for d in 0...last {
                let i = (from + d) % (last + 1)
                if name(i).lowercased().hasPrefix(wanted) { return go(&self, i) }
            }
            return true
        default: return false
        }
    }
    mutating func chooseAllRows(of n: Int32) -> Bool {
        guard let s = tree.lists[n]?.selection, !s.isSingle else { return false }
        edit { s.change(.all, &$0) }
        return true
    }
    /// The list that has the keys, if its rows can be chosen.
    var choosingList: Int32? { tree.isAlive(focus) && tree.lists[focus.index]?.selection != nil ? focus.index : nil }
}
