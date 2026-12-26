// LoomAgents/Answers.swift
// What agents get to hear.

public import Loom
public import LoomFlow

/// Writes outlines as text, one element a line:
///
///     @4 button "Save" [press] disabled
public struct Teller: Sendable {
    /// More lines than this are never written. What is left out is counted.
    public var limit = 200
    public init() {}

    /// An element in one line.
    public func line(_ e: Outline.Element) -> String {
        var s = "\(e.id.text) \(e.role.rawValue)"
        if !e.label.isEmpty { s += " " + quoted(e.label) }
        if !e.value.isEmpty { s += " = " + quoted(e.value) }
        if !e.actions.isEmpty { s += " ["; for (i, a) in e.actions.enumerated() { s += (i == 0 ? "" : ", ") + a }; s += "]" }
        if e.state.contains(.disabled) { s += " disabled" }
        if e.state.contains(.selected) { s += " selected" }
        if e.state.contains(.focused) { s += " focused" }
        if e.state.contains(.grave) { s += " can't be undone" }
        if let note = e.note { s += " note " + quoted(note) }
        return s
    }

    /// An element and what is in it, down to a depth. Below that, it tells how much more there is.
    public func tell(_ o: Outline, from start: Int = 0, depth: Int = 2) -> String {
        guard start < o.elements.count else { return "" }
        var s = "", i = start, n = 0
        let top = o.elements[start].depth
        while i < o.elements[start].end {
            let e = o.elements[i], d = e.depth &- top
            if n == limit { s += "… \(o.elements[start].end &- i) more; look at one of these\n"; break }
            for _ in 0..<d { s += "  " }
            s += line(e)
            n &+= 1
            if d >= depth, e.end > i &+ 1 { s += "  … \(e.end &- i &- 1) inside"; i = e.end } else { i &+= 1 }
            s += "\n"
        }
        return s
    }

    /// Single elements, each with the path to it.
    public func tell(_ o: Outline, elements list: [Int], since old: UInt32 = .max) -> String {
        var s = ""
        for (n, i) in list.enumerated() {
            if n == limit { s += "… \(list.count &- n) more\n"; break }
            s += (o.elements[i].born > old ? "new " : "") + line(o.elements[i])
            if o.elements[i].born > old, o.elements[i].end > i &+ 1 { s += "  … \(o.elements[i].end &- i &- 1) inside" }
            var p = o.elements[i].parent, path = ""
            while p > 0 { if !o.elements[p].label.isEmpty { path = " in " + quoted(o.elements[p].label) + path }; p = o.elements[p].parent }
            s += path + "\n"
        }
        return s
    }

    /// Answers what only needs to look. `nil` if something has to be done, or the interface itself has to be asked.
    public func answer(_ r: Request, _ o: Outline) -> String? {
        switch r {
        case .look(nil, let depth): return "epoch \(o.epoch)\n" + tell(o, depth: depth)
        case .look(.some(let id), let depth):
            guard let i = o.place(of: id) else { return "gone: \(id.text)\n" }
            return "epoch \(o.epoch)\n" + tell(o, from: i, depth: depth)
        case .find(let text, let role): let l = o.find(text, role: role); return l.isEmpty ? "nothing\n" : tell(o, elements: l)
        case .notes: let l = o.noted; return l.isEmpty ? "nothing\n" : tell(o, elements: l)
        case .changes(let old): return "epoch \(o.epoch)\n" + tell(o, elements: o.changes(since: old), since: old)
        case .help: return Request.manual + "\n"
        case .rows, .act, .undo, .watch, .windows, .why, .rest, .picture: return nil
        }
    }

    public func tell(_ r: Command.Outcome, _ id: NodeID) -> String {
        switch r {
        case .done(let e): "done, epoch \(e)\n"
        case .gone: "gone: \(id.text)\n"
        case .changed(let e): "changed in epoch \(e): look at \(id.text) again\n"
        case .disabled: "disabled: \(id.text)\n"
        case .unknown: "\(id.text) can't do that\n"
        case .needsConfirmation: "this can't be undone: add confirm if it is what you were asked to do\n"
        }
    }

    private func quoted(_ t: String) -> String {
        var s = "\"", n = 0
        for c in t.unicodeScalars {
            if n == 300 { s += "…"; break }
            if c == "\n" { s += "\\n" } else { if c == "\"" || c == "\\" { s += "\\" }; s.unicodeScalars.append(c) }
            n &+= 1
        }
        return s + "\""
    }
}

extension UI {
    /// Does what an agent says, and tells what came of it. This is all it takes to drive an interface from a test or a pipe.
    public mutating func answer(_ line: String, by author: Author, _ teller: Teller = Teller()) -> String {
        do { return answer(try Request(line), by: author, teller) } catch { return "mistake: \(error.text)\n" }
    }
    public mutating func answer(_ r: Request, by author: Author, _ teller: Teller = Teller()) -> String {
        switch r {
        case .rows(let id, let from, let count):
            let first = max(from - 1, 0)
            guard let o = describe(rows: first..<first &+ count, of: id) else { return "\(id.text) isn't a list\n" }
            // The numbers in it are of no use: these rows don't exist.
            var s = ""
            for i in o.children(of: 0) {
                s += "row \(o.elements[i].value):"
                for k in i &+ 1..<max(o.elements[i].end, i &+ 1) where !o.elements[k].label.isEmpty {
                    s += " " + o.elements[k].label + (o.elements[k].value.isEmpty ? "" : " = " + o.elements[k].value) + ";"
                }
                s += "\n"
            }
            return s
        case .act(let id, var action, let seen, let isConfirmed):
            if case .show(let row) = action { action = .show(row: max(row - 1, 0)) }
            return teller.tell(apply(Command(id, action, by: author, seen: seen, isConfirmed: isConfirmed)), id)
        case .undo: return undo(by: author) ? "done, epoch \(epoch &+ 1)\n" : "your last step isn't the last one\n"
        case .why:
            if !explainsRemakes { explainsRemakes = true; return "from now on it is noted: use the program, and ask again\n" }
            let all = remakes
            if all.isEmpty { return "nothing was made again\n" }
            var s = ""
            for r in all {
                s += "\(r.id.text) \(r.name)" + (r.repeats > 0 ? ", \(r.repeats + 1) times" : "") + ": \(r.parts) parts, \(r.elements) elements"
                s += (r.action.isEmpty ? "" : ", after \u{201C}\(r.action)\u{201D}") + (r.author == .person ? "" : " by an agent") + "\n"
                for w in r.reasons { s += "    \(w)\n" }
            }
            return s
        default: let o = outline(); return teller.answer(r, o) ?? "only over a connection\n"
        }
    }
}
