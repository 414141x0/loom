// Loom/DisplayList.swift
// What of the elements can be seen, as a list for the GPU. What was painted before is kept, copied or moved.

import FontDrawing
import FontLayout
import LoomFoundation
import LoomLayout

/// How large the window is, and when it is.
public struct Viewport: Equatable, BitwiseCopyable, Sendable {
    /// In points.
    public var width: Float = 0, height: Float = 0
    /// Pixels in a point.
    public var scale: Float = 1
    /// When what is painted now will be seen, in seconds from any start.
    public var time = 0.0

    @inline(__always) func pixels(_ p: SIMD2<Float>) -> SIMD2<Int32> {
        let v = (p * scale).rounded(.toNearestOrAwayFromZero)
        return SIMD2(Int32(min(max(v.x, -1e9), 1e9)), Int32(min(max(v.y, -1e9), 1e9)))
    }
    /// A length in quarters of a pixel, as instances have them.
    @inline(__always) func quarters(_ v: Float) -> UInt16 { UInt16(max(min(v * scale * 4, 60_000), 0)) }
}

/// Everything a renderer needs to paint an interface.
///
/// ``instances`` is all there is, in the order in which it is painted. Each instance is in a space, and moving a space moves all that is
/// in it without touching an instance. ``takeChangedInstances()`` and ``takeAtlasChanges()`` tell what has to go to the GPU again.
public struct DisplayList: ~Copyable {
    public internal(set) var view = Viewport()
    public internal(set) var instances: [Instance.Record] = []
    /// Where spaces are. The first one is the window.
    var records: [SpaceRecord] = []
    /// Whether something moves by itself, so that there has to be another frame.
    public internal(set) var isMoving = false

    var atlas = Atlas()
    var glazier = Glazier()
    /// Drawings as they were painted last.
    var drawn = Attached<Drawn>()

    /// Where the next list is made from this one.
    var next: [Instance.Record] = []
    /// How elements were painted.
    var traces = UniqueArray<Trace>()
    /// What has changed since the renderer asked.
    private var changed: Range<Int>?
    /// Instances that the last update has made, and that it has copied.
    private(set) var painted = 0, copied = 0

    init() {}

    /// How an element was painted.
    struct Trace: BitwiseCopyable {
        /// Where its instances begin, counted from its parent's, and how many there are: its own, and with those in it.
        var start: Int32 = 0, own: Int32 = 0, total: Int32 = 0
        /// Where it was, in pixels from where its parent was.
        var place = SIMD2<Int32>(0, 0), size = SIMD2<Int32>(-1, -1)
        /// Whether something in it was too far away to be painted.
        var isPartial = false
    }

    /// Coordinates of an instance have 16 bits. Farther away than this from the corner of its space, nothing is painted.
    static let reach: Int32 = 8000

    // MARK: - For renderers

    /// Where the spaces of the instances are, as the shader reads them.
    public var spaceWords: [SpaceRecord.Words] { records.map { $0.words } }
    /// The light, all kinds of glass, and glass that runs together, as the shader reads them. `materials` and `panes` say where these begin.
    public var lightWords: (all: [SIMD4<Float>], materials: Int, panes: Int) { glazier.words }
    /// For each picture of what is behind floating glass, how many instances are in it. Most of the time, there is none.
    public var frosts: [Int] { glazier.frosts }
    /// Which instances are others than when this was called last.
    public mutating func takeChangedInstances() -> Range<Int>? { defer { changed = nil }; return changed }

    private mutating func note(_ r: Range<Int>) {
        changed = changed.map { min($0.lowerBound, r.lowerBound)..<max($0.upperBound, r.upperBound) } ?? r
    }

    // MARK: - Updating

    /// Brings everything up to date with the tree. Returns whether it looks different.
    mutating func update(_ tree: inout Tree) -> Bool {
        painted = 0; copied = 0
        while traces.count < tree.nodes.count { traces.append(Trace()) }
        startMotions(&tree)
        let hasChanges = tree.needsPaint || !tree.repaints.isEmpty || !tree.boxes.moved.isEmpty
        // Where things are isn't news, but those who ask get the right places.
        if tree.needsSpaces || !tree.boxes.moved.isEmpty { tree.hasMoved = true }
        paint(&tree)
        if tree.needsSpaces || isMoving {
            placeSpaces(&tree)
            // A list was scrolled far. What is in it is counted from another place now.
            if tree.needsPaint { paint(&tree); placeSpaces(&tree) }
            tree.needsSpaces = false
        }
        layGlass(&tree, isOther: hasChanges)
        let isLitAnew = glazier.takeIsNew()
        return hasChanges || changed != nil || isMoving || isLitAnew
    }

    /// An element is gone.
    mutating func forget(_ n: Int32) {
        if let d = drawn[n] { atlas.pictures.remove(d.handle); drawn[n] = nil }
        glazier.panes[n] = nil
        if Int(n) < traces.count { traces[n] = Trace() }
    }

    /// Brings the instances up to date.
    private mutating func paint(_ tree: inout Tree) {
        for n in tree.boxes.moved where tree.boxes.isUsed(n) {
            let origin = tree.boxes[n].origin, parent = tree.boxes[n].parent
            if view.pixels(origin + tree.boxes[n].size) &- view.pixels(origin) != traces[n].size { tree.repaint(n) }
            tree.markPath(parent >= 0 ? parent : n)
            tree.needsSpaces = true
        }
        tree.boxes.forgetMoved()
        // Most of the time, what looks different takes as many instances as before.
        if !tree.needsPaint {
            for n in tree.repaints where tree.boxes.isUsed(n) && tree.nodes[n].flags.contains(.repaint) {
                // What can't be seen is painted when it can.
                guard !tree.isShown(n) || patch(n, &tree) else { tree.needsPaint = true; break }
                tree.nodes[n].flags.remove(.repaint)
            }
        }
        if tree.needsPaint {
            for n in tree.repaints where tree.boxes.isUsed(n) { tree.markPath(n) }
            rebuild(&tree)
            if atlas.isFull {
                // Without what isn't shown any more, there may be enough room.
                atlas.forgetUnused()
                tree.repaintAll()
                rebuild(&tree)
            }
            tree.needsPaint = false
        }
        tree.repaints.removeAll(keepingCapacity: true)
    }

    /// Makes a new list from the old one.
    private mutating func rebuild(_ tree: inout Tree) {
        atlas.isFull = false
        next.removeAll(keepingCapacity: true)
        let before = painted
        // Everything lies over the sky.
        add(Instance(.sky, quarters(.zero, view.pixels(SIMD2(view.width, view.height))), .white, space: 0))
        emit(tree.root, Around(), &tree)
        for o in tree.overlays { emit(o, Around(), &tree) }
        copied &+= next.count &- (painted &- before)
        swap(&instances, &next)
        // What is the same doesn't have to go to the GPU again.
        let n = min(instances.count, next.count)
        var a = 0, b = instances.count
        while a < n, instances[a] == next[a] { a &+= 1 }
        if b == next.count { while b > a, instances[b &- 1] == next[b &- 1] { b &-= 1 } }
        if a < b { note(a..<b) }
    }

    /// What an element has to know of its parent to be painted.
    private struct Around {
        /// Where the parent is now, and where it was when it was painted, in pixels of the space.
        var at = SIMD2<Int32>(0, 0), was = SIMD2<Int32>(0, 0)
        /// Where its instances began in the old list, and where they begin now. The first one is the sky.
        var from = 1, base = 1
        var space = 0
        /// Whether everything has to be painted again.
        var isForced = false
    }

    /// Puts an element and what is in it into the new list. Returns whether something was left out because it is too far away.
    @discardableResult
    private mutating func emit(_ n: Int32, _ around: Around, _ tree: inout Tree) -> Bool {
        let origin = tree.boxes[n].origin, place = view.pixels(origin), flags = tree.nodes[n].flags, trace = traces[n]
        let first = next.count, old = around.from &+ Int(trace.start)
        let isForced = around.isForced || !flags.isDisjoint(with: [.force, .isNew])
        var here = around.at &+ place, there = around.was &+ trace.place
        let isSame = here == there
        traces[n].start = Int32(truncatingIfNeeded: first &- around.base)
        traces[n].place = place
        // Nothing is new: all of it is copied.
        if !isForced, flags.isDisjoint(with: [.repaint, .path]), isSame || !trace.isPartial {
            copy(old..<old &+ Int(trace.total), by: here &- there, space: around.space)
            return trace.isPartial
        }
        tree.nodes[n].flags.subtract([.repaint, .path, .force, .isNew])
        let size = view.pixels(origin + tree.boxes[n].size) &- place
        traces[n].size = size
        if any(here .> Self.reach) || any(here &+ size .< -Self.reach) {
            traces[n].own = 0; traces[n].total = 0; traces[n].isPartial = true
            tree.nodes[n].flags.insert(.force)
            return true
        }

        var isPartial = trace.isPartial, inside = around.space
        let slot = Int(tree.spaces.slot(of: n)), isWhole = slot >= 0 && tree.spaces[n]?.isWhole == true
        if isWhole { here = .zero; there = .zero; inside = SpaceRecord.number(ofSlot: slot) }
        if isForced || flags.contains(.repaint) || (isPartial && !isSame) {
            isPartial = paintOwn(n, at: here, size, space: inside, tree)
            painted &+= next.count &- first
        } else {
            copy(old..<old &+ Int(trace.own), by: here &- there, space: inside)
        }
        traces[n].own = Int32(truncatingIfNeeded: next.count &- first)

        if slot >= 0, !isWhole { here = .zero &- (tree.spaces[n]?.anchor ?? .zero); there = here; inside = SpaceRecord.number(ofSlot: slot) }
        let forThose = Around(at: here, was: there, from: old, base: first, space: inside, isForced: isForced)
        var c = tree.boxes[n].first
        while c >= 0 {
            if !tree.boxes[c].style.isDetached, !tree.boxes[c].isSkipped, emit(c, forThose, &tree) { isPartial = true }
            c = tree.boxes[c].next
        }
        if slot >= 0, tree.boxes[n].style.scrolls.contains(.vertical), tree.boxes[n].extent.y > tree.boxes[n].size.y + 0.5 {
            paintBar(n, space: SpaceRecord.number(ofSlot: slot) &+ 1, tree)
        }
        traces[n].total = Int32(truncatingIfNeeded: next.count &- first)
        traces[n].isPartial = isPartial
        // Those in a space of their own stay there when this one moves.
        return slot < 0 && isPartial
    }

    /// Takes instances over from the old list. Those in the same space move along.
    private mutating func copy(_ r: Range<Int>, by d: SIMD2<Int32>, space: Int) {
        if r.isEmpty { return }
        let start = next.count
        next.append(contentsOf: instances[r])
        if d == .zero { return }
        let move = Instance.offset(d &* 4), s = UInt16(truncatingIfNeeded: space)
        for k in start..<next.count where next[k][12] == s { next[k] &+= move }
    }

    /// Paints an element where it was, if that takes as many instances as before.
    private mutating func patch(_ n: Int32, _ tree: inout Tree) -> Bool {
        if !tree.nodes[n].flags.isDisjoint(with: [.isNew, .force, .path]) { return false }
        let p = position(of: n, tree), start = firstInstance(of: n, tree), origin = tree.boxes[n].origin
        next.removeAll(keepingCapacity: true)
        let isPartial = paintOwn(n, at: p.at, view.pixels(origin + tree.boxes[n].size) &- view.pixels(origin), space: p.space, tree)
        if atlas.isFull || next.count != Int(traces[n].own) || isPartial != traces[n].isPartial { return false }
        for k in next.indices { instances[start &+ k] = next[k] }
        painted &+= next.count
        if !next.isEmpty { note(start..<start &+ next.count) }
        return true
    }

    // MARK: - Where things were painted

    /// The space an element is in, and where in it.
    /// - Parameter isOutside: Whether the space that is wanted is the one around the element, also if it has its own.
    func position(of n: Int32, isOutside: Bool = false, _ tree: borrowing Tree) -> (space: Int, at: SIMD2<Int32>) {
        var at = SIMD2<Int32>(0, 0), i = n
        while i >= 0 {
            let slot = tree.spaces.slot(of: i)
            if slot >= 0, i != n || !isOutside, let s = tree.spaces[slot: slot], s.isWhole || i != n {
                return (SpaceRecord.number(ofSlot: Int(slot)), s.isWhole ? at : at &- s.anchor)
            }
            at = at &+ traces[i].place
            if tree.nodes[i].flags.contains(.isOverlay) { break }
            i = tree.boxes[i].parent
        }
        return (0, at)
    }
    /// The same, in pixels of the screen.
    func corner(of n: Int32, _ tree: borrowing Tree) -> (at: SIMD2<Float>, scale: Float) {
        let p = position(of: n, tree), r = records[p.space]
        return (r.offset + SIMD2<Float>(p.at) * r.scale, r.scale)
    }
    func firstInstance(of n: Int32, _ tree: borrowing Tree) -> Int {
        var start = 1, i = n
        while i >= 0 {
            start &+= Int(traces[i].start)
            if tree.nodes[i].flags.contains(.isOverlay) { break }
            i = tree.boxes[i].parent
        }
        return start
    }
}
