// Loom/Outline.swift
// The interface as those see it who don't look at pixels: VoiceOver, agents and tests.

public import LoomFlow
import LoomFoundation
import LoomLayout

/// An immutable picture of what there is at an epoch. It can be read on any thread, by any number of readers.
public struct Outline: Sendable {
    /// One element, as those who can't see it get to know it.
    public struct Element: Sendable {
        public let id: NodeID
        public let role: Role
        public let state: NodeState
        public let label: String, value: String
        /// What can be done with it: "press", "set", "show", and what the program has added.
        public let actions: [String]
        public let frame: UI.Frame
        /// Numbers in `elements`. All that is in it comes right after it, up to `end`.
        public let parent: Int
        public internal(set) var end: Int
        public let depth: Int
        /// When it changed last, and when something in it did.
        public let epoch: UInt32, inner: UInt32
        /// When it was made. 0 for rows of a list: that one comes into sight is no news.
        public let born: UInt32
        /// Who has caused the last change.
        public let author: Author
        /// What a person has said about it, for whoever works on the program.
        public let note: String?
    }

    public let epoch: UInt32
    public private(set) var elements: [Element] = []
    /// Where elements are, by the numbers of their nodes.
    private var places: [Int32]

    init(of tree: borrowing Tree, capacity: Int) {
        epoch = tree.epoch
        places = [Int32](repeating: -1, count: tree.nodes.count)
        elements.reserveCapacity(capacity)
        add(tree.root, parent: -1, depth: 0, at: .zero, tree)
        for n in tree.overlays where !tree.nodes[n].flags.contains(.isLeaving) { add(n, parent: 0, depth: 1, at: .zero, tree) }
        elements[0].end = elements.count
    }

    private mutating func add(_ n: Int32, parent: Int, depth: Int, at: SIMD2<Double>, _ tree: borrowing Tree) {
        let corner = at + SIMD2<Double>(tree.boxes[n].origin + tree.offset(of: n)), role = tree.nodes[n].role, own = elements.count
        if role != .none {
            places[Int(n)] = Int32(truncatingIfNeeded: own)
            let size = tree.boxes[n].size, isNamed = !tree.nodes[n].label.isEmpty || role == .row || role == .window
            elements.append(Element(
                id: tree.id(n), role: role, state: tree.nodes[n].state.intersection(.told),
                label: isNamed ? tree.nodes[n].label : tree.words(in: n), value: tree.nodes[n].value,
                actions: (tree.actions[n]?.names ?? []) + (tree.lists.has(n) ? ["show"] : []),
                frame: UI.Frame(x: Float(corner.x), y: Float(corner.y), width: max(size.x, 0), height: max(size.y, 0)),
                parent: parent, end: own &+ 1, depth: depth,
                epoch: tree.nodes[n].epoch, inner: tree.nodes[n].inner, born: tree.nodes[n].born, author: tree.nodes[n].author, note: tree.notes[n]))
        }
        // The text of a button is told already.
        if role == .button, !tree.nodes[n].label.isEmpty { return }
        let inside = corner - tree.scroll(of: n)
        var c = tree.boxes[n].first
        while c >= 0 {
            if tree.nodes[c].flags.isDisjoint(with: [.isOverlay, .isLeaving]), !tree.isAside(c) {
                add(c, parent: role == .none ? parent : own, depth: role == .none ? depth : depth &+ 1, at: inside, tree)
            }
            c = tree.boxes[c].next
        }
        if role != .none { elements[own].end = elements.count }
    }

    // MARK: - Looking

    /// Where an element is in `elements`, or `nil` if it is gone.
    public func place(of id: NodeID) -> Int? {
        guard id.index >= 0, Int(id.index) < places.count, places[Int(id.index)] >= 0 else { return nil }
        let i = Int(places[Int(id.index)])
        return elements[i].id == id ? i : nil
    }
    public subscript(id: NodeID) -> Element? { place(of: id).map { elements[$0] } }

    /// Elements directly in another one.
    public func children(of i: Int) -> [Int] {
        var list: [Int] = [], c = i &+ 1
        while c < elements[i].end { list.append(c); c = elements[c].end }
        return list
    }

    /// Elements that have changed after an epoch. What hasn't is skipped as a whole, and so is what is in new ones.
    public func changes(since old: UInt32) -> [Int] {
        var list: [Int] = [], i = 0
        while i < elements.count {
            if elements[i].inner <= old { i = elements[i].end; continue }
            if elements[i].epoch > old { list.append(i) }
            i = elements[i].born > old ? elements[i].end : i &+ 1
        }
        return list
    }

    /// Elements about which there is a note.
    public var noted: [Int] { elements.indices.filter { elements[$0].note != nil } }
    /// Elements whose label or value has a text in it, whatever its case.
    public func find(_ text: String, role: Role? = nil) -> [Int] {
        let wanted = text.lowercased()
        return elements.indices.filter { i in
            guard role == nil || elements[i].role == role else { return false }
            return elements[i].label.lowercased().contains(text: wanted) || elements[i].value.lowercased().contains(text: wanted)
        }
    }
}

extension Tree {
    /// All texts in an element, one after another.
    fileprivate func words(in n: Int32) -> String {
        var words = "", pending = [n]
        while let i = pending.popLast() {
            if let t = texts[i] { words += words.isEmpty ? t.string : " " + t.string }
            var c = boxes[i].last
            while c >= 0 { if !isAside(c) { pending.append(c) }; c = boxes[c].previous }
        }
        return words
    }
}

extension UI {
    /// What there is after the last update. It is made when somebody asks, and only once for all who do.
    public mutating func outline() -> Outline {
        if let o = outlined, o.epoch == tree.epoch, !tree.hasMoved { return o }
        let o = Outline(of: tree, capacity: outlined.map { $0.elements.count &+ 16 } ?? 256)
        outlined = o
        tree.hasMoved = false
        return o
    }
}
