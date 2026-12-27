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
    /// Where it is and how it moves. Its place, its size and its ends are filled in after each layout.
    var place = Composition.Place()
    /// How far a finger has pulled it beyond its ends. It follows less and less.
    var excess = SIMD2<Double>(0, 0)
    init(isWhole: Bool) { self.isWhole = isWhole; place.scrolls = !isWhole }
}

extension Tree {
    /// How far the content of an element can be scrolled.
    func longestScroll(of n: Int32) -> SIMD2<Double> {
        var size = SIMD2<Double>(boxes[n].extent)
        // The sum of many rows is more exact than their box.
        if let l = lists[n] { size.y = l.heights.total + Double(boxes[n].style.padding.top + boxes[n].style.padding.bottom) }
        return pointwiseMax(size - SIMD2<Double>(boxes[n].size), .zero)
    }
    /// The nearest place that an element can be scrolled to. Where reading goes to the left, so does what can't be seen yet: less than 0.
    func scrollable(_ n: Int32, _ p: SIMD2<Double>) -> SIMD2<Double> {
        let far = longestScroll(of: n), isMirrored = boxes[n].isMirrored
        return SIMD2(min(max(p.x, isMirrored ? -far.x : 0), isMirrored ? 0 : far.x), min(max(p.y, 0), far.y))
    }
    /// Where to scroll so that a child begins where the first one does, for each child. An extra one is only room at an end.
    func stops(_ n: Int32) -> [SIMD2<Double>] {
        let pad = boxes[n].style.padding, isAcross = boxes[n].style.scrolls.contains(.horizontal), now = scroll(of: n)
        var all: [SIMD2<Double>] = [], room: Float = 0, c = present(boxes[n].first)
        while c >= 0 {
            let b = boxes[c]
            c = present(b.next)
            if b.style.isExtra { if all.isEmpty { room = isAcross ? b.size.x : b.size.y }; continue }
            if b.style.isDetached { continue }
            let x = b.isMirrored ? b.origin.x + b.size.x - boxes[n].size.x + pad.start + room : b.origin.x - pad.start - room
            all.append(scrollable(n, isAcross ? SIMD2(Double(x), now.y) : SIMD2(now.x, Double(b.origin.y - pad.top - room))))
        }
        return all
    }
    /// The stop that is nearest to a place, and which child is there.
    func stop(_ n: Int32, near p: SIMD2<Double>) -> (at: SIMD2<Double>, child: Int) {
        var best = (at: scrollable(n, p), child: 0), least = Double.infinity
        for (i, s) in stops(n).enumerated() { let d = s - p, way = d.x.magnitude + d.y.magnitude; if way < least { least = way; best = (s, i) } }
        return best
    }

    /// Scrolls an element, at once or little by little. Returns whether it wasn't there already.
    @discardableResult
    mutating func scroll(_ n: Int32, to p: SIMD2<Double>, glides: Bool = false, at time: Double) -> Bool {
        guard let s = spaces[n]?.place else { return false }
        let to = scrollable(n, p)
        if to == s.scroll { return false }
        let way = s.scroll - to
        spaces[n]?.place.glide = glides ? s.glide.onward(.smooth(duration: 0.35), by: Float(way.y), at: time) : .none
        spaces[n]?.place.x = glides ? s.x.onward(.smooth(duration: 0.35), by: Float(way.x), at: time) : .none
        spaces[n]?.place.scroll = to
        spaces[n]?.place.scrolled = time
        needsSpaces = true
        share(n)
        return true
    }

    /// Lets those that scroll together with an element be where it is.
    mutating func share(_ n: Int32) { if rails.has(n) { for k in others(onRailOf: n) { follow(k, n) } } }
    /// Lets a new element be where those are that it scrolls together with.
    mutating func join(_ n: Int32) { if rails.has(n), let k = others(onRailOf: n).first { follow(n, k) } }
    private func others(onRailOf n: Int32) -> [Int32] {
        rails.allSlots.compactMap { let k = rails.element(at: $0); return k >= 0 && k != n && rails[slot: $0] == rails[n] && spaces.has(k) ? k : nil }
    }
    private mutating func follow(_ k: Int32, _ n: Int32) {
        guard let s = spaces[n] else { return }
        spaces[k]?.excess.x = s.excess.x
        animate(k) { p in p.scroll.x = s.place.scroll.x; p.x = s.place.x; p.pose.x = s.place.pose.x; p.scrolled = s.place.scrolled }
    }

    /// Lets something in an element's space begin to move.
    mutating func animate(_ n: Int32, _ change: (inout Composition.Place) -> Void) {
        guard spaces.has(n) else { return }
        change(&spaces[n]!.place)
        needsSpaces = true
    }
}

extension DisplayList {
    // MARK: - Motions

    /// Lets elements glide that are somewhere else than they were painted.
    mutating func startMotions(_ tree: inout Tree) {
        for n in tree.boxes.moved where tree.boxes.isUsed(n) {
            guard !isCalm, !tree.nodes[n].flags.contains(.isLeaving), let a = tree.nodes[n].motion, let s = tree.spaces[n], s.isWhole else { continue }
            let d = tree.nodes[n].flags.contains(.isNew) ? birthplace(of: n, tree) : SIMD2<Float>(traces[n].place) / view.scale - tree.boxes[n].origin
            // What is in the hand is where the finger is.
            if d == .zero || tree.isInHand(n) { continue }
            let time = view.time
            tree.animate(n) { p in
                if d.x != 0 || !p.x.isNone { p.x = p.x.onward(a, by: d.x, at: time) }
                if d.y != 0 || !p.y.isNone { p.y = p.y.onward(a, by: d.y, at: time) }
            }
        }
    }

    /// Where something new comes from, counted from where it belongs. Glass of one liquid splits off from the piece next to it.
    private func birthplace(of n: Int32, _ tree: borrowing Tree) -> SIMD2<Float> {
        let from = tree.boxes[n].previous >= 0 ? tree.boxes[n].previous : tree.boxes[n].next
        guard tree.nodes[n].look.glass != nil, tree.merges(n), from >= 0,
              !tree.nodes[tree.boxes[n].parent].flags.contains(.isNew), !tree.nodes[from].flags.contains(.isNew) else { return .zero }
        return tree.boxes[from].origin - tree.boxes[n].origin
    }

    // MARK: - Places

    /// Tells the composition where spaces belong and how they get there.
    mutating func placeSpaces(_ tree: inout Tree) {
        let slots = tree.spaces.allSlots
        composition.places = [Composition.Place](repeating: Composition.Place(), count: slots.count)
        for slot in slots {
            let n = tree.spaces.element(at: slot)
            guard n >= 0, var s = tree.spaces[slot: slot] else { continue }
            let p = position(of: n, isOutside: true, tree)
            s.place.outer = Int32(p.space); s.place.at = SIMD2<Float>(p.at)
            s.place.size = tree.boxes[n].size; s.place.isMirrored = tree.boxes[n].isMirrored; s.place.radius = radius(of: n, tree)
            s.place.settle(view.time)
            if s.place.scrolls {
                let far = tree.longestScroll(of: n)
                s.place.scroll = tree.scrollable(n, s.place.scroll)
                s.place.far = far.y; s.place.bar = Self.barLength(s.place.size.y, of: tree.boxes[n].extent.y)
                // Before places in it get too large, they are counted from somewhere else.
                let q = SIMD2<Int32>(clamping: SIMD2<Int64>((s.place.scroll(at: view.time) * Double(view.scale)).rounded(.toNearestOrAwayFromZero)))
                if any(SIMD2<UInt32>(truncatingIfNeeded: q &- s.place.anchor &+ 4096) .> 8192) {
                    s.place.anchor = (q &+ 2048) & ~4095
                    tree.repaintAll(in: n)
                }
            }
            tree.spaces[slot: slot] = s
            composition.places[Int(slot)] = s.place
        }
    }
}
