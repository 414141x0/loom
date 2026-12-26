// Loom/Spaces.swift
// What moves, scrolls or fades as one.

import LoomFoundation
import LoomLayout

/// Something that moves or shows as one, with all that is in it.
///
/// Instances say which space they are in, and the GPU looks up where that is. So scrolling a million rows changes one number.
struct Space {
    /// Whether the element itself is in it, or only what is in the element.
    var isWhole: Bool
    var clips = false
    var opacity: Float = 1
    /// How far it is scrolled, in points.
    var scroll = SIMD2<Double>(0, 0)
    /// The pixel from which places in it are counted, so that they fit into 16 bits.
    var anchor = SIMD2<Int32>(0, 0)
    /// How far it still is from where it belongs, in points.
    var x: Motion?, y: Motion?
    /// How far its opacity still is from what it will be.
    var fade: Motion?
    /// How far scrolling still is from where it goes.
    var glide: Motion?
    /// When it was scrolled last.
    var scrolled = -10.0

    init(isWhole: Bool) { self.isWhole = isWhole }
}

extension SpaceRecord {
    /// Each space has two records: one for what is in it, and after that one for its scroll bar.
    static func number(ofSlot slot: Int) -> Int { slot &* 2 &+ 1 }
}

extension Tree {
    /// How far the content of an element can be scrolled.
    func longestScroll(of n: Int32) -> SIMD2<Double> {
        var size = SIMD2<Double>(boxes[n].extent)
        // The sum of many rows is more exact than their box.
        if let l = lists[n] { size.y = l.heights.total + Double(boxes[n].style.padding.top + boxes[n].style.padding.bottom) }
        return pointwiseMax(size - SIMD2<Double>(boxes[n].size), .zero)
    }

    /// Scrolls an element, at once or little by little. Returns whether it wasn't there already.
    @discardableResult
    mutating func scroll(_ n: Int32, to p: SIMD2<Double>, glides: Bool = false, at time: Double) -> Bool {
        guard let s = spaces[n] else { return false }
        let to = pointwiseMin(pointwiseMax(p, .zero), longestScroll(of: n))
        if to == s.scroll { return false }
        spaces[n]?.glide = glides ? Motion.onward(s.glide, .smooth, by: s.scroll.y - to.y, at: time) : nil
        spaces[n]?.scroll = to
        spaces[n]?.scrolled = time
        needsSpaces = true
        return true
    }
}

extension DisplayList {
    // MARK: - Motions

    /// Lets elements glide that are somewhere else than they were painted.
    mutating func startMotions(_ tree: inout Tree) {
        for n in tree.boxes.moved where tree.boxes.isUsed(n) {
            guard let spring = tree.nodes[n].motion, let s = tree.spaces[n], s.isWhole else { continue }
            let d = tree.nodes[n].flags.contains(.isNew) ? birthplace(of: n, tree) : SIMD2(SIMD2<Float>(traces[n].place) / view.scale - tree.boxes[n].origin)
            if d == .zero { continue }
            if d.x != 0 || s.x != nil { tree.spaces[n]?.x = Motion.onward(s.x, spring, by: d.x, at: view.time) }
            if d.y != 0 || s.y != nil { tree.spaces[n]?.y = Motion.onward(s.y, spring, by: d.y, at: view.time) }
        }
    }

    /// Where something new comes from, counted from where it belongs. Glass of one liquid splits off from the piece next to it.
    private func birthplace(of n: Int32, _ tree: borrowing Tree) -> SIMD2<Double> {
        let from = tree.boxes[n].previous >= 0 ? tree.boxes[n].previous : tree.boxes[n].next
        guard tree.nodes[n].look.glass != nil, tree.merges(n), from >= 0,
              !tree.nodes[tree.boxes[n].parent].flags.contains(.isNew), !tree.nodes[from].flags.contains(.isNew) else { return .zero }
        return SIMD2<Double>(tree.boxes[from].origin - tree.boxes[n].origin)
    }

    // MARK: - Places

    /// Works out where spaces are.
    mutating func placeSpaces(_ tree: inout Tree) {
        let slots = tree.spaces.allSlots, count = slots.count &* 2 &+ 1
        if records.count != count { records = [SpaceRecord](repeating: SpaceRecord(), count: count) }
        records[0] = SpaceRecord()
        isMoving = false
        var isKnown = [Bool](repeating: false, count: slots.count)
        for s in slots { place(s, &isKnown, &tree) }
    }

    /// Works out where a space is, after those around it.
    private mutating func place(_ slot: Int32, _ isKnown: inout [Bool], _ tree: inout Tree) {
        let n = tree.spaces.element(at: slot)
        guard n >= 0, !isKnown[Int(slot)], var s = tree.spaces[slot: slot] else { return }
        isKnown[Int(slot)] = true
        let p = position(of: n, isOutside: true, tree)
        if p.space > 0 { place(Int32(truncatingIfNeeded: p.space / 2), &isKnown, &tree) }
        let outer = records[p.space], size = tree.boxes[n].size

        var r = SpaceRecord(), corner = outer.offset + SIMD2<Float>(p.at) * outer.scale
        if s.x != nil || s.y != nil {
            let away = SIMD2(Float(rest(of: &s.x)), Float(rest(of: &s.y)))
            corner += (away * view.scale).rounded(.toNearestOrAwayFromZero)
        }
        r.offset = corner
        r.scale = outer.scale; r.clip = outer.clip; r.radius = outer.radius
        r.opacity = outer.opacity * min(max(s.opacity + Float(rest(of: &s.fade, within: 0.004)), 0), 1)
        if s.clips {
            let end = corner + SIMD2<Float>(view.pixels(size)) * outer.scale
            r.clip = SIMD4(max(outer.clip.x, corner.x), max(outer.clip.y, corner.y), min(outer.clip.z, end.x), min(outer.clip.w, end.y))
            if tree.nodes[n].look.radius > 0 { r.radius = tree.nodes[n].look.radius * view.scale }
        }

        var bar = outer
        if !s.isWhole {
            let far = tree.longestScroll(of: n)
            s.scroll = pointwiseMin(pointwiseMax(s.scroll, .zero), far)
            let scroll = s.scroll + SIMD2(0, rest(of: &s.glide))
            let q = SIMD2<Int32>(clamping: SIMD2<Int64>((scroll * Double(view.scale)).rounded(.toNearestOrAwayFromZero)))
            r.offset = corner - SIMD2<Float>(q &- s.anchor)
            // Before places in it get too large, they are counted from somewhere else.
            if any(SIMD2<UInt32>(truncatingIfNeeded: q &- s.anchor &+ 4096) .> 8192) {
                s.anchor = (q &+ 2048) & ~4095
                tree.repaintAll(in: n)
            }
            bar.opacity = outer.opacity * Float(min(max(1.4 - (view.time - s.scrolled), 0) / 0.3, 1))
            if bar.opacity > 0 { isMoving = true }
            let room = size.y - Self.barLength(size.y, of: tree.boxes[n].extent.y) - 4, down = far.y > 0 ? Float(scroll.y / far.y) * room + 2 : 0
            bar.offset = (corner + SIMD2(tree.boxes[n].isMirrored ? 2 : size.x - 8, down) * view.scale).rounded(.toNearestOrAwayFromZero)
        }
        let i = SpaceRecord.number(ofSlot: Int(slot))
        records[i] = r; records[i &+ 1] = bar
        tree.spaces[slot: slot] = s
    }

    /// How far a motion still is from its end. It goes away when it is there.
    private mutating func rest(of m: inout Motion?, within limit: Double = 0.1) -> Double {
        guard let now = m else { return 0 }
        if now.isDone(view.time, within: limit) { m = nil; return 0 }
        isMoving = true
        return now.at(view.time).value
    }
}
