// Loom/Tree.swift
// The elements there are, how they hang together, and what has changed about them.

import LoomFlow
import LoomFoundation
import LoomLayout

/// The elements of an interface.
///
/// An element is a number. Its place in the tree and its size are in `boxes`, what it is in `nodes`, and what only some
/// elements have, such as a text, is attached to them. Whoever changes an element marks it, so that those who come after,
/// which are the layout, the display list and the outline, find what is new without looking at the rest.
struct Tree: ~Copyable {
    var boxes = Boxes()
    var nodes = UniqueArray<Node>()
    let root: Int32

    // What some elements have.
    var parts = Attached<Part>(), actions = Attached<Actions>(), spaces = Attached<Space>()
    /// Which part of a text is chosen, and texts in which one can choose.
    var chosen = Attached<Range<Int>>(), scopes = Attached<Void>()
    /// What is copied before a text.
    var marks = Attached<String>()
    var texts = Attached<TextBlock>(), arts = Attached<Art>(), fields = Attached<Field>(), lists = Attached<List>()
    var manners = Attached<Manner>()
    /// What an overlay is next to, if that isn't what it was made in.
    var anchors = Attached<NodeID>()
    /// Where an overlay is, if it isn't next to an element.
    var points = Attached<SIMD2<Float>>()
    /// Which elements scroll sideways together.
    var rails = Attached<UInt64>()
    /// What somebody has said about elements.
    var notes = Attached<String>()
    /// Values that programs keep for as long as an element is there.
    var kept = Attached<[Kept]>()
    /// What elements do after a while.
    var alarms = Attached<Alarm>()
    /// Those who want to know how large an element is.
    var readers = Attached<Cell<SIMD2<Float>>>()

    /// Whether some list still finds out how high its rows are.
    var isMeasuring = false
    /// Whether something has ever been in front of those after it.
    /// Whether somebody has ever asked where the pointer is.
    var hasWays = false
    var hasRaised = false
    /// What a finger holds.
    var grip: Grip?
    /// Elements over all others, the last one on top.
    var overlays: [Int32] = []
    /// Glass over something else than what it is in, in the order in which it came.
    var floats: [Int32] = []
    /// Those that have come and have a way to do so, and those that go.
    var arrived: [Int32] = [], leaving: [Int32] = []
    /// Which child an element shall be scrolled to once everything has its place, and whether it glides there.
    var goals: [(node: NodeID, child: Int, glides: Bool)] = []
    /// Elements that are kept from now on, or shown again.
    var turned: [Int32] = []

    // What the display list has to do.
    /// Elements that look different.
    var repaints: [Int32] = []
    /// Whether instances may come or go, and whether something may have moved that is a space.
    var needsPaint = true, needsSpaces = true

    // What others are told.
    /// Counts the times that something could be told about has changed.
    var epoch: UInt32 = 1
    /// Whose change led to what is made now.
    var writer = Author.person
    /// Whether what is made now is no news to anybody.
    var isQuiet = false
    /// Whether an outline of this epoch would have other places in it.
    var hasMoved = false

    init() {
        var style = BoxStyle()
        style.align = .stretch
        root = boxes.make(style)
        nodes.append(Node())
        nodes[root].role = .window
    }

    // MARK: - Coming and going

    /// Makes an element in another one.
    mutating func make(_ role: Role, _ key: Identity, in parent: Int32, before next: Int32, mirrored: Bool) -> Int32 {
        let n = boxes.make(mirrored: mirrored)
        if Int(n) == nodes.count { nodes.append(Node()) } else {
            let old = nodes[n].generation
            nodes[n] = Node()
            nodes[n].generation = old &+ 1
        }
        nodes[n].key = key; nodes[n].role = role
        nodes[n].born = isQuiet ? 0 : epoch &+ 1
        boxes.insert(n, into: parent, before: next)
        repaint(n); touch(n)
        return n
    }

    /// Frees an element with all that is attached to it. Those in it have to be freed as well.
    mutating func release(_ n: Int32) {
        if spaces.has(n) || nodes[n].look.glass != nil { needsSpaces = true }
        parts[n] = nil; actions[n] = nil; spaces[n] = nil; texts[n] = nil; arts[n] = nil; fields[n] = nil; lists[n] = nil
        kept[n] = nil; alarms[n] = nil; readers[n] = nil; manners[n] = nil; anchors[n] = nil; points[n] = nil; notes[n] = nil; chosen[n] = nil; scopes[n] = nil; marks[n] = nil; rails[n] = nil
        if nodes[n].flags.contains(.isLeaving) { leaving.removeAll { $0 == n } }
        if nodes[n].flags.contains(.floats) { floats.removeAll { $0 == n } }
        if nodes[n].flags.contains(.isOverlay) { overlays.removeAll { $0 == n }; needsPaint = true }
        nodes[n].key = .root
        nodes[n].generation &+= 1
        boxes.release(n)
    }

    func isAlive(_ id: NodeID) -> Bool { boxes.isUsed(id.index) && nodes[id.index].generation == id.generation }
    func id(_ n: Int32) -> NodeID { NodeID(index: n, generation: nodes[n].generation) }

    // MARK: - Marks

    /// Says that something others are told about an element is different now.
    mutating func touch(_ n: Int32) {
        guard n >= 0 else { return }
        if isQuiet { hasMoved = true; return }
        nodes[n].epoch = epoch &+ 1
        nodes[n].author = writer
        var i = n
        while i >= 0, nodes[i].inner != epoch &+ 1 { nodes[i].inner = epoch &+ 1; i = boxes[i].parent }
    }
    /// Says that an element looks different.
    mutating func repaint(_ n: Int32) {
        if nodes[n].flags.contains(.repaint) { return }
        nodes[n].flags.insert(.repaint)
        repaints.append(n)
    }
    /// Says that what is directly in an element has moved, came or went.
    mutating func markPath(_ n: Int32) {
        needsPaint = true
        var i = n
        while i >= 0, !nodes[i].flags.contains(.path) { nodes[i].flags.insert(.path); i = boxes[i].parent }
    }
    /// Says that everything in an element looks different.
    mutating func repaintAll(in n: Int32) { nodes[n].flags.insert(.force); markPath(n) }
    mutating func repaintAll() {
        nodes[root].flags.insert(.force)
        for o in overlays { nodes[o].flags.insert(.force) }
        needsPaint = true
    }

    // MARK: - Relations

    /// Whether an element isn't kept for later, nor in something that is.
    func isShown(_ n: Int32) -> Bool {
        var i = n
        while i >= 0 { if isAside(i) { return false }; i = boxes[i].parent }
        return true
    }
    /// Whether an element itself is there without being seen.
    /// How much farther than its box the ground of an element goes, to the left, up, to the right and down.
    func bleeding(_ n: Int32) -> Edges {
        let f = frame(of: n), all = boxes[root], pad = all.style.padding, left = all.isMirrored ? pad.end : pad.start, right = all.isMirrored ? pad.start : pad.end
        func out(_ way: Float, _ inset: Float) -> Float { way < inset + 0.5 ? way + 8 : 0 }
        return Edges(start: out(f.x, left), top: out(f.y, pad.top), end: out(all.size.x - f.x - f.width, right), bottom: out(all.size.y - f.y - f.height, pad.bottom))
    }
    @inline(__always) func isAside(_ n: Int32) -> Bool { boxes[n].isSkipped || nodes[n].flags.contains(.isOut) }

    func depth(of n: Int32) -> Int {
        var d = 0, i = n
        while i >= 0 { d &+= 1; i = boxes[i].parent }
        return d
    }

    /// What glass is in, as far as running together goes.
    func cluster(of n: Int32) -> Int32 {
        var p = boxes[n].parent
        while p >= 0, nodes[p].flags.contains(.isWrapper) { p = boxes[p].parent }
        return p
    }
    /// Whether glass in an element is of one liquid with the glass next to it.
    func merges(_ n: Int32) -> Bool { let p = cluster(of: n); return p >= 0 && nodes[p].look.reach > 0 }

    /// The colours of the window.
    var theme: Theme { parts[root]?.surroundings.theme ?? Surroundings().theme }
    /// The colours around an element.
    func theme(at n: Int32) -> Theme {
        var t = theme
        t.isLight = nodes[n].flags.contains(.hasLightInk)
        return t
    }

    // MARK: - Places

    /// Where an element is in the window, in points.
    func frame(of n: Int32) -> UI.Frame {
        // The parts can be large, and only their sum small.
        var p = SIMD2<Double>(0, 0), i = n
        while i >= 0 {
            p += SIMD2<Double>(boxes[i].origin + offset(of: i))
            if nodes[i].flags.contains(.isOverlay) { break }
            i = boxes[i].parent
            if i >= 0 { p -= scroll(of: i) }
        }
        return UI.Frame(x: Float(p.x), y: Float(p.y), width: max(boxes[n].size.x, 0), height: max(boxes[n].size.y, 0))
    }
    /// How far from its place an element is seen once it rests.
    @inline(__always) func offset(of n: Int32) -> SIMD2<Float> {
        let s = spaces.slot(of: n)
        guard s >= 0, let p = spaces[slot: s]?.place, !p.scrolls else { return .zero }
        return SIMD2(p.pose.x, p.pose.y)
    }
    /// How far what is in an element is scrolled.
    @inline(__always) func scroll(of n: Int32) -> SIMD2<Double> {
        let s = spaces.slot(of: n)
        return s < 0 ? .zero : spaces[slot: s]?.place.scroll ?? .zero
    }

    /// The innermost element at a place, of those on top. `isWanted` says which are wanted even though they don't show.
    func deepest(at p: SIMD2<Float>, _ isWanted: (BoxStyle) -> Bool = { _ in false }) -> Int32 {
        for o in overlays.reversed() where nodes[o].flags.isDisjoint(with: [.isLeaving, .isGhost]) && frame(of: o).contains(p.x, p.y) { return descend(o, SIMD2(p - boxes[o].origin), isWanted) ?? o }
        return descend(root, SIMD2(p), isWanted) ?? -1
    }
    /// - Parameter p: The place, from the corner of the element.
    private func descend(_ n: Int32, _ p: SIMD2<Double>, _ isWanted: (BoxStyle) -> Bool) -> Int32? {
        let isInside = p.x >= 0 && p.y >= 0 && p.x < Double(boxes[n].size.x) && p.y < Double(boxes[n].size.y)
        var q = p
        if let s = spaces[n] {
            if s.place.clips, !isInside { return nil }
            if s.place.scrolls { q += s.place.scroll }
        }
        // Those in front are asked first.
        var raised = hasRaised ? boxes[n].last : -1
        while raised >= 0 {
            if nodes[raised].flags.contains(.isRaised), let found = descend(raised, q - SIMD2(boxes[raised].origin + offset(of: raised)), isWanted) { return found }
            raised = boxes[raised].previous
        }
        var c = boxes[n].last
        while c >= 0 {
            if spaces.has(c) || !boxes.isAway(c, q), !boxes[c].style.isDetached, !boxes[c].isSkipped,
               let found = descend(c, q - SIMD2(boxes[c].origin + offset(of: c)), isWanted) { return found }
            c = boxes[c].previous
        }
        guard isInside else { return nil }
        // What can't be seen lets through what is under it.
        let shows = actions.has(n) || texts.has(n) || fields.has(n) || arts.has(n) || !nodes[n].look.fill.isClear || n == root
        return shows || isWanted(boxes[n].style) ? n : nil
    }
}
