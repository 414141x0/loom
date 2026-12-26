// Loom/Remakes.swift
// Why something was made again.

import LoomLayout
import LoomFoundation
public import LoomFlow

/// A part of an interface that was made again by itself, and why.
///
/// Turn on ``UI/explainsRemakes``, use the program, and look at ``UI/remakes``. From a terminal, `loom <program> why` does both.
public struct Remake: Sendable {
    /// When that was seen, and how many are left out before this one because they were the same.
    public let time: Double
    public internal(set) var repeats = 0
    /// What was made again, by the text that stands closest to it.
    public let id: NodeID, name: String
    /// Where the values are declared that have changed, and what they were and are.
    public let reasons: [String]
    /// What was done, and by whom.
    public let action: String, author: Author
    /// How many parts ran because of it, and how many elements they went through.
    public let parts: Int, elements: Int
}

struct RemakeLog {
    var all: [Remake] = [], name = "", author = Author.person
    /// More than anybody reads.
    static let limit = 200
}

extension UI {
    /// Whether to note why parts of it are made again. It costs a little, so it is off until somebody asks.
    public var explainsRemakes: Bool {
        get { flow.explains }
        set { flow.explains = newValue; if !newValue { log = RemakeLog() } }
    }
    /// What was made again since ``explainsRemakes`` was turned on, the last one at the end.
    public var remakes: [Remake] { log.all }

    /// Runs a part, and notes why.
    mutating func explain(_ n: Int32, _ observer: Int32) {
        let reasons = flow.reasons(for: observer), before = work, id = tree.id(n)
        run(n)
        let r = Remake(
            time: time, id: id, name: nearestName(n), reasons: reasons.isEmpty ? ["the look of everything"] : reasons, action: log.name, author: log.author,
            parts: work.parts - before.parts, elements: work.elements - before.elements)
        // Something that changes sixty times a second would push out all the rest.
        if let l = log.all.last, l.id == r.id, l.action == r.action, l.reasons.map(Self.place) == r.reasons.map(Self.place) {
            log.all[log.all.count - 1] = Remake(time: r.time, repeats: l.repeats + 1, id: id, name: r.name, reasons: r.reasons, action: r.action, author: r.author, parts: r.parts, elements: r.elements)
        } else { log.all.append(r) }
        if log.all.count > RemakeLog.limit { log.all.removeFirst(RemakeLog.limit / 4) }
    }
    /// A reason without its values.
    private static func place(_ s: String) -> Substring { s.prefix { $0 != "," } }

    /// What an element says, or else what is in it or around it.
    private func nearestName(_ n: Int32) -> String {
        var i = n
        while i >= 0 {
            var pending = [i], left = 40
            while let k = pending.popLast(), left > 0 {
                left -= 1
                if tree.fields.has(k) || !tree.nodes[k].label.isEmpty { return tree.nodes[k].role.rawValue + " \u{201C}" + tree.nodes[k].label.prefix(40) + "\u{201D}" }
                var c = tree.boxes[k].last
                while c >= 0 { pending.append(c); c = tree.boxes[c].previous }
            }
            i = tree.boxes[i].parent
        }
        return "window"
    }
}
