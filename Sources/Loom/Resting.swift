// Loom/Resting.swift
// What an interface has come to know, for a program that goes on where one before it has ended.

import LoomFlow
package import LoomFoundation
import LoomLayout

extension Tree {
    /// Where an element is, from what each one around it is called. It is the same whenever the program runs, if hashes are.
    func path(_ n: Int32) -> Identity { n < 0 ? .root : path(boxes[n].parent).adding(nodes[n].key.rawValue) }
}

extension UI {
    /// All that is kept, and where.
    package func eachKept(_ body: (Identity, AnyObject) -> Void) {
        for s in tree.kept.allSlots {
            let n = tree.kept.element(at: s)
            if n >= 0, let all = tree.kept[slot: s] { for k in all { body(tree.path(n).adding(k.key.rawValue), k.object) } }
        }
    }
    /// How far everything is scrolled that isn't at its beginning.
    package var scrolls: [Identity: SIMD2<Double>] {
        var all: [Identity: SIMD2<Double>] = [:]
        for s in tree.spaces.allSlots {
            let n = tree.spaces.element(at: s)
            if n >= 0, let p = tree.spaces[slot: s]?.place, p.scrolls, p.scroll != .zero { all[tree.path(n)] = p.scroll }
        }
        return all
    }
    /// Scrolls everything to where it was.
    package mutating func scroll(to all: [Identity: SIMD2<Double>]) {
        for s in tree.spaces.allSlots {
            let n = tree.spaces.element(at: s)
            if n >= 0, let p = all[tree.path(n)] { _ = tree.scroll(n, to: p, at: time) }
        }
    }
}
