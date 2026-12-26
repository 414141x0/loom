// LoomLayout/Boxes.swift
// A tree of boxes that knows what in it is out of date.

import LoomFoundation

/// Boxes in boxes, in flat arrays.
///
/// A box is a number. The tree is laid out in two halves, so that texts can be measured in between, all at once:
///
///     boxes.solveWidths(of: root, width: 800)
///     for i in boxes.measures { boxes.setHeight(i, textHeight(i, boxes[i].size.x)) }
///     boxes.solveHeights(of: root, height: 600)
///
/// Only what has changed is done again, along with what follows from it.
public struct Boxes: ~Copyable {
    struct Flags: OptionSet, BitwiseCopyable {
        let rawValue: UInt16
        /// Its content or style has changed.
        static let stale = Flags(rawValue: 1)
        /// Something in it is stale.
        static let path = Flags(rawValue: 2)
        /// On the list of the second sweep.
        static let visited = Flags(rawValue: 4)
        /// Its children have to be put again.
        static let place = Flags(rawValue: 8)
        static let isUsed = Flags(rawValue: 16)
        /// Reads from right to left.
        static let mirrored = Flags(rawValue: 32)
        static let moved = Flags(rawValue: 64)
        /// Something in it may be outside of it.
        static let spills = Flags(rawValue: 128)
        /// On its parent's list of those that have to be looked at.
        static let listed = Flags(rawValue: 256)
        /// A column in which some have another width, and all else is as before.
        static let some = Flags(rawValue: 512)
        /// An alternative that isn't the one.
        static let skipped = Flags(rawValue: 1024)
    }

    /// What is known of one box.
    public struct Box: BitwiseCopyable {
        public internal(set) var parent: Int32 = -1
        public internal(set) var first: Int32 = -1, last: Int32 = -1
        public internal(set) var next: Int32 = -1, previous: Int32 = -1
        /// The first of those in it that are stale or have something stale in them, and its own place on the list of its parent.
        /// The others needn't be looked at, however many they are.
        var firstDirty: Int32 = -1, nextDirty: Int32 = -1, previousDirty: Int32 = -1
        var flags: Flags = [.isUsed, .stale]
        public internal(set) var style = BoxStyle()
        /// What its content needs at least and what it would like. For leaves, this comes from outside.
        var leastContent = SIMD2<Float>(0, 0), content = SIMD2<Float>(0, 0)
        /// The same for the whole box.
        public internal(set) var least = SIMD2<Float>(0, 0), natural = SIMD2<Float>(0, 0)
        /// From the top to the first line of writing.
        public internal(set) var baseline: Float = 0
        /// From the corner of the parent.
        public internal(set) var origin = SIMD2<Float>(0, 0)
        public internal(set) var size = SIMD2<Float>(-1, -1)
        /// How much room the children take, with the padding. More than `size` where it scrolls.
        public internal(set) var extent = SIMD2<Float>(0, 0)
        public var isMirrored: Bool { flags.contains(.mirrored) }
        /// Whether another alternative was taken.
        public var isSkipped: Bool { flags.contains(.skipped) }
        var isDirty: Bool { !flags.isDisjoint(with: [.stale, .path]) }
        /// What is in it has to be arranged again, not only something deeper.
        var needsPlacing: Bool { !flags.isDisjoint(with: [.stale, .place]) }
    }

    /// Nobody else has a hold of these, and the compiler knows: no change has to ask first whether to make a copy.
    var boxes = UniqueArray<Box>()
    private var free: [Int32] = []
    /// Leaves whose width has changed. Their heights are wanted before `solveHeights`.
    public private(set) var measures: [Int32] = []
    /// Boxes with another origin or size than before.
    public private(set) var moved: [Int32] = []
    /// Alternatives that are seen now and weren't before, or the other way round.
    public private(set) var turned: [Int32] = []
    private var visited: [Int32] = [], order: [Int32] = [], stack: [Int32] = []
    var shares: [Share] = []
    /// How many boxes the last layout has looked at.
    public private(set) var visits = 0

    public init() {}

    public var count: Int { boxes.count &- free.count }
    /// All numbers are less than this.
    public var limit: Int { boxes.count }
    @inline(__always) public subscript(i: Int32) -> Box { boxes[i] }

    /// How wide the content of a leaf would like to be, as it was last said.
    public func wanted(_ i: Int32) -> Float { boxes[i].content.x }

    // MARK: - The tree

    /// Makes a box without a parent, and returns its number.
    public mutating func make(_ style: BoxStyle = BoxStyle(), mirrored: Bool = false) -> Int32 {
        var b = Box()
        b.style = style
        if mirrored { b.flags.insert(.mirrored) }
        if let i = free.popLast() { boxes[i] = b; return i }
        boxes.append(b)
        return Int32(truncatingIfNeeded: boxes.count &- 1)
    }

    /// Puts a box that has no parent before one of the children, or after all of them.
    public mutating func insert(_ i: Int32, into parent: Int32, before next: Int32 = -1) {
        let previous = next < 0 ? boxes[parent].last : boxes[next].previous
        boxes[i].parent = parent; boxes[i].next = next; boxes[i].previous = previous
        if previous < 0 { boxes[parent].first = i } else { boxes[previous].next = i }
        if next < 0 { boxes[parent].last = i } else { boxes[next].previous = i }
        mark(parent)
        if boxes[i].isDirty { enlist(i); mark(i) }
    }

    /// Puts a box on the list of what its parent has to look at. Detached boxes are laid out by themselves.
    private mutating func enlist(_ i: Int32) {
        let p = boxes[i].parent
        if p < 0 || boxes[i].style.isDetached || boxes[i].flags.contains(.listed) { return }
        let next = boxes[p].firstDirty
        boxes[i].nextDirty = next; boxes[i].previousDirty = -1
        if next >= 0 { boxes[next].previousDirty = i }
        boxes[p].firstDirty = i
        boxes[i].flags.insert(.listed)
    }
    private mutating func delist(_ i: Int32) {
        let b = boxes[i]
        guard b.flags.contains(.listed) else { return }
        if b.previousDirty >= 0 { boxes[b.previousDirty].nextDirty = b.nextDirty } else { boxes[b.parent].firstDirty = b.nextDirty }
        if b.nextDirty >= 0 { boxes[b.nextDirty].previousDirty = b.previousDirty }
        boxes[i].flags.remove(.listed)
    }

    /// Takes a box out of its parent, with all that is in it.
    public mutating func detach(_ i: Int32) {
        let b = boxes[i]
        guard b.parent >= 0 else { return }
        delist(i)
        if b.previous < 0 { boxes[b.parent].first = b.next } else { boxes[b.previous].next = b.next }
        if b.next < 0 { boxes[b.parent].last = b.previous } else { boxes[b.next].previous = b.previous }
        boxes[i].parent = -1; boxes[i].next = -1; boxes[i].previous = -1
        setSkipped(i, false)
        mark(b.parent)
    }

    /// Frees one box. Those in it have to be freed as well.
    public mutating func release(_ i: Int32) { boxes[i].flags = []; free.append(i) }
    public func isUsed(_ i: Int32) -> Bool { i >= 0 && Int(i) < boxes.count && boxes[i].flags.contains(.isUsed) }

    // MARK: - Changes

    /// Says that a box has to be laid out again.
    public mutating func mark(_ i: Int32) {
        boxes[i].flags.insert(.stale)
        var at = i
        while !boxes[at].style.isDetached {
            enlist(at)
            at = boxes[at].parent
            if at < 0 || boxes[at].flags.contains(.path) { return }
            boxes[at].flags.insert(.path)
        }
    }

    /// Changes what a box asks for. Nothing happens if it asks for the same.
    public mutating func setStyle(_ i: Int32, _ style: BoxStyle, mirrored: Bool = false) {
        let b = boxes[i]
        if b.style == style, b.isMirrored == mirrored { return }
        // The parent goes by these, not only by what the box would like.
        if b.parent >= 0, !b.style.isPlaced(like: style) { mark(b.parent) }
        if style.isDetached { delist(i) }
        // All of them can be seen from now on.
        if b.style.arrangement == .first, style.arrangement != .first {
            var c = b.first; while c >= 0 { setSkipped(c, false); c = boxes[c].next }
        }
        boxes[i].style = style
        if mirrored { boxes[i].flags.insert(.mirrored) } else { boxes[i].flags.remove(.mirrored) }
        mark(i)
    }

    /// How wide the content of a leaf has to be and would like to be. Its height has to be measured again.
    public mutating func setWidths(_ i: Int32, least: Float, natural: Float) {
        boxes[i].leastContent.x = least; boxes[i].content.x = natural
        mark(i)
    }
    /// How high the content of a leaf is at the width it has got.
    public mutating func setHeight(_ i: Int32, _ height: Float, baseline: Float = 0) {
        boxes[i].leastContent.y = height; boxes[i].content.y = height
        let b = boxes[i], line = baseline + b.style.padding.top
        if b.baseline == line { return }
        boxes[i].baseline = line
        // Those next to it may stand on the same line, also if its height is as before.
        if b.parent >= 0, !b.style.isDetached { boxes[b.parent].flags.insert(.stale) }
    }
    /// Moves a box without laying out anything. For owners of `free` and detached boxes.
    public mutating func setOrigin(_ i: Int32, _ origin: SIMD2<Float>) {
        boxes[i].style.place = origin
        if boxes[i].origin == origin { return }
        boxes[i].origin = origin
        if boxes[i].parent >= 0, !boxes[i].style.isDetached { spill(boxes[i].parent) }
        noteMove(i)
    }
    /// Says where a part of a `leaf` is, and how large.
    public mutating func setFrame(_ i: Int32, _ origin: SIMD2<Float>, _ size: SIMD2<Float>) {
        if boxes[i].origin == origin, boxes[i].size == size { return }
        boxes[i].origin = origin; boxes[i].size = size
        noteMove(i)
    }
    @inline(__always) func isLeaf(_ i: Int32) -> Bool { boxes[i].first < 0 || boxes[i].style.arrangement == .leaf }
    private mutating func noteMove(_ i: Int32) {
        if boxes[i].flags.contains(.moved) { return }
        boxes[i].flags.insert(.moved)
        moved.append(i)
    }
    /// Empties `moved` and `turned`, once somebody has seen to them.
    public mutating func forgetMoved() {
        for i in moved { boxes[i].flags.remove(.moved) }
        moved.removeAll(keepingCapacity: true)
    }
    public mutating func forgetTurned() { turned.removeAll(keepingCapacity: true) }

    /// Takes the first alternative that fits. That is a choice between constraints, but one that hangs on nothing except the width, which is
    /// known by now, so there is nothing to search.
    mutating func choose(_ i: Int32, room: Float) {
        var c = boxes[i].first, it: Int32 = -1
        while c >= 0 {
            let b = boxes[c]
            if !b.style.isDetached { it = c; if b.natural.x <= room + 0.01 { break } }
            c = b.next
        }
        c = boxes[i].first
        while c >= 0 { setSkipped(c, c != it); c = boxes[c].next }
    }
    private mutating func setSkipped(_ c: Int32, _ v: Bool) {
        if boxes[c].isSkipped == v { return }
        if v { boxes[c].flags.insert(.skipped) } else { boxes[c].flags.remove(.skipped) }
        turned.append(c)
    }

    /// Whether a layout for this size would change anything.
    public func needsLayout(_ root: Int32, width: Float, height: Float) -> Bool {
        let b = boxes[root]
        return !b.flags.isDisjoint(with: [.stale, .path]) || b.size != SIMD2(width, height)
    }

    // MARK: - Layout

    /// The first half: how wide everything is.
    /// - Parameter width: The width of the root, or `nil` for as wide as it would like to be, up to `limit`.
    public mutating func solveWidths(of root: Int32, width: Float?, limit: Float = .infinity) {
        measures.removeAll(keepingCapacity: true); visited.removeAll(keepingCapacity: true); order.removeAll(keepingCapacity: true)
        // What is stale, parents first.
        stack.append(root)
        while let i = stack.popLast() {
            order.append(i)
            var c = boxes[i].firstDirty
            while c >= 0 { stack.append(c); c = boxes[c].nextDirty }
        }
        // Up.
        for i in order.reversed() where boxes[i].flags.contains(.stale) { wish(i, 0) }
        // Down.
        let r = Int(root), wide = width ?? boxes[r].style.clamp(min(boxes[r].natural.x, limit), 0)
        if boxes[r].size.x != wide { boxes[r].size.x = wide; boxes[r].flags.insert(.stale); noteMove(root) }
        visit(root)
        var k = 0
        while k < visited.count {
            let i = visited[k]
            k &+= 1
            if isLeaf(i) { measures.append(i); continue }
            if boxes[i].needsPlacing { shareWidth(i) } else {
                var c = boxes[i].firstDirty
                let isSome = boxes[i].flags.contains(.some)
                while c >= 0 { if isSome { setWidthAlone(c, in: i) } else { visit(c) }; c = boxes[c].nextDirty }
            }
        }
        visits = order.count &+ visited.count
    }

    /// The second half: how high everything is, and where.
    public mutating func solveHeights(of root: Int32, height: Float?, limit: Float = .infinity) {
        // Up. Parents come before their children in `visited`.
        for i in visited.reversed() where isLeaf(i) || boxes[i].needsPlacing { wish(i, 1) }
        // Down.
        let r = Int(root), high = height ?? boxes[r].style.clamp(min(boxes[r].natural.y, limit), 1)
        if boxes[r].size.y != high { boxes[r].size.y = high; boxes[r].flags.insert(.place); noteMove(root) }
        order.removeAll(keepingCapacity: true)
        order.append(root)
        var k = 0
        while k < order.count {
            let i = order[k]
            k &+= 1
            if isLeaf(i), boxes[i].style.arrangement != .free {
                boxes[i].extent = .zero
                var c = boxes[i].first
                while c >= 0 { boxes[c].flags.subtract([.stale, .path, .place, .listed, .some]); c = boxes[c].next }
            }
            else if boxes[i].needsPlacing { put(i) }
            else {
                // All in it want what they wanted before. Only what is deeper is new.
                var c = boxes[i].firstDirty
                let isSome = boxes[i].flags.contains(.some)
                while c >= 0 { if isSome { putAcross(c, in: i) } else { order.append(c) }; c = boxes[c].nextDirty }
            }
            // Nobody asks for the links of a list that is empty.
            boxes[i].firstDirty = -1
            boxes[i].flags.subtract([.stale, .path, .visited, .place, .listed, .some])
        }
        visits &+= order.count
    }

    private mutating func spill(_ i: Int32) {
        var i = i
        while i >= 0, !boxes[i].flags.contains(.spills) { boxes[i].flags.insert(.spills); i = boxes[i].parent }
    }
    /// Whether nothing in a box is at a place, counted from its parent's corner.
    @inline(__always) public func isAway(_ i: Int32, _ p: SIMD2<Double>) -> Bool {
        if boxes[i].flags.contains(.spills) { return false }
        let a = SIMD2<Double>(boxes[i].origin), b = a + SIMD2<Double>(boxes[i].size)
        return p.x < a.x || p.y < a.y || p.x >= b.x || p.y >= b.y
    }

    /// Puts a box on the list of the second sweep.
    @inline(__always) mutating func visit(_ i: Int32) {
        if boxes[i].flags.contains(.visited) { return }
        boxes[i].flags.insert(.visited)
        visited.append(i)
    }
    @inline(__always) mutating func setWidth(_ c: Int32, _ w: Float) {
        let b = Int(c)
        if boxes[b].size.x != w { boxes[b].size.x = w; boxes[b].flags.insert(.place); noteMove(c); visit(c) }
        else if !boxes[b].flags.isDisjoint(with: [.stale, .path]) { visit(c) }
    }
    @inline(__always) mutating func set(_ c: Int32, origin: SIMD2<Float>, height: Float, in p: Int32) {
        let b = Int(c), end = origin + SIMD2(boxes[b].size.x, height), size = boxes[p].size
        if boxes[b].flags.contains(.spills) || any(origin .< -0.01) || any(end .> size + 0.01) { spill(p) }
        let isOther = boxes[b].size.y != height
        if isOther { boxes[b].flags.insert(.place) }
        if isOther || boxes[b].origin != origin { boxes[b].size.y = height; boxes[b].origin = origin; noteMove(c) }
        if isOther || boxes[b].flags.contains(.visited) { order.append(c) }
    }
}
