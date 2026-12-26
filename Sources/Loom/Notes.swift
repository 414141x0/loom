// Loom/Notes.swift
// Pointing at something, and saying what is wrong with it.

import LoomFlow
import LoomFoundation
import LoomLayout

extension UI {
    /// Lets a person point at something and write a note about it. It becomes a part of what agents see of that element: pointing takes a moment,
    /// where describing which button on which page is meant takes a paragraph.
    public mutating func beginNote() { letGo(); choose(nil); isNoting = true }
    /// Whether the next press picks what a note is about.
    public internal(set) var isPickingForNote: Bool {
        get { isNoting }
        set { isNoting = newValue; if !newValue { mark(-1) } }
    }

    /// The smallest thing at a place that has a name.
    func notable(at p: SIMD2<Float>) -> Int32 {
        var n = tree.deepest(at: p) { _ in true }
        while n >= 0, tree.nodes[n].role == .none || tree.nodes[n].role == .row { n = tree.nodes[n].flags.contains(.isOverlay) ? -1 : tree.boxes[n].parent }
        return max(n, tree.root)
    }
    /// Shows what a note would be about.
    mutating func mark(_ n: Int32) {
        if tree.isAlive(marked) { if marked.index == n { return }; tree.nodes[marked.index].state.remove(.ringed); tree.repaint(marked.index) }
        marked = n < 0 ? .none : tree.id(n)
        if n >= 0 { tree.nodes[n].state.insert(.ringed); tree.repaint(n) }
    }
    mutating func pickForNote(at p: SIMD2<Float>) {
        let n = notable(at: p), about = noteAbout, id = tree.id(n)
        pointer.start = p
        isNoting = false
        mark(n)
        edit { $0[about] = id }
    }
    /// What is asked for a note, over everything else.
    mutating func noteField() {
        part(input: 2) { ui in
            let about = ui.noteAbout, said = ui.noteSaid
            guard let id = ui[about], ui.tree.isAlive(id) else { return }
            ui.popover("Note", Style.menu.padding(10).gap(8).width(280), at: .pointer, close: { $0[about] = nil }) { ui in
                let old = ui.tree.notes[id.index] ?? "", words = ui.state(old)
                ui.text("What about it?", .caption.secondary)
                ui.field("Note", ui[words], isMultiline: true) { $1[words] = $0 }
                ui.row(.width(.fill).gap(8)) { ui in
                    ui.spacer()
                    ui.button("Cancel", .borderless) { $0[about] = nil }
                    ui.button("Leave note", .prominent, key: KeyChord(.enter, .command)) { $0[said] = $0[words] }
                }
            }
        }
    }
    /// Takes over what somebody has written.
    mutating func attendToNotes() {
        let about = noteAbout, said = noteSaid
        if about.value == nil, !isNoting, tree.isAlive(marked) { mark(-1) }
        guard let text = said.value else { return }
        if let id = about.value, tree.isAlive(id) { note(text, on: id.index) }
        edit { $0[said] = nil; $0[about] = nil }
    }
    /// Leaves a note on an element, or takes it away if there is nothing in it.
    mutating func note(_ text: String, on n: Int32) {
        tree.notes[n] = text.isEmpty ? nil : text
        tree.touch(n)
    }
}
