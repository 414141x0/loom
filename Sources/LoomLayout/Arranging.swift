// LoomLayout/Arranging.swift
// The four sweeps, for one box.

import LoomFoundation

/// One of those who share a length.
struct Share { var box: Int32, weight: Float, least: Float, most: Float, size: Float, isFixed: Bool }

extension Boxes {
    // MARK: - Up

    /// What a box needs and would like along an axis, from its children. Its parent hears of it if that is something else than before.
    mutating func wish(_ i: Int32, _ axis: Int) {
        let b = boxes[i], s = b.style
        var least = b.leastContent[axis], natural = b.content[axis], baseline: Float = -1
        if b.first >= 0, s.arrangement != .free, s.arrangement != .leaf {
            least = 0; natural = 0
            if axis == 0, s.arrangement == .table {
                columnWishes(b)
                for e in shares { least += e.least; natural += e.most }
                least += Float(shares.count &- 1) * s.gap; natural += Float(shares.count &- 1) * s.gap
            }
            let along = (s.arrangement == .row && axis == 0) || (s.arrangement == .column && axis == 1)
            if s.arrangement == .table, axis == 0 {
            } else if axis == 1, s.arrangement == .flow || s.arrangement == .grid || s.arrangement == .table || s.arrangement == .lanes {
                natural = lines(i, places: false); least = natural; baseline = firstLine(b)
            } else {
                var n: Float = 0, c = b.first, widest = SIMD2<Float>(0, 0)
                while c >= 0 {
                    let child = boxes[c]
                    if !child.style.isDetached, s.arrangement == .first {
                        // It can be as narrow as the narrowest, and would like to be the first. How high it is, the one that was taken says.
                        if axis == 0 { least = n == 0 ? child.least.x : min(least, child.least.x); if n == 0 { natural = child.natural.x } }
                        else if !child.isSkipped { least = child.least.y; natural = child.natural.y; baseline = child.baseline }
                        n += 1
                    } else if !child.style.isDetached, !(child.style.isExtra && s.arrangement == .stack) {
                        // Parts of what isn't known yet count as what the child would like.
                        if along {
                            least += child.least[axis]; natural += child.natural[axis]
                            widest = SIMD2(max(widest.x, child.least[axis]), max(widest.y, child.natural[axis]))
                        }
                        else if axis == 0, s.arrangement == .flow { least = max(least, child.least.x); natural += child.natural.x }
                        else { least = max(least, child.least[axis]); natural = max(natural, child.natural[axis]) }
                        if baseline < 0 { baseline = child.baseline }
                        n += 1
                    }
                    c = child.next
                }
                if along, s.isEven { least = widest.x * n; natural = widest.y * n }
                if n > 1, along || (axis == 0 && s.arrangement == .flow) {
                    natural += (n - 1) * s.gap
                    if along { least += (n - 1) * s.gap }
                }
                if axis == 0, s.arrangement == .grid || s.arrangement == .lanes { least = min(least, s.columnWidth) }
            }
        } else if axis == 1, s.arrangement == .free, b.first >= 0, natural == 0 {
            var c = b.first
            while c >= 0 { natural = max(natural, boxes[c].style.place.y + boxes[c].natural.y); c = boxes[c].next }
        }
        least += s.inset(axis); natural += s.inset(axis)
        if s.scrolls(axis) { least = 0 }
        let l = s.length(axis)
        if l.kind == .points { least = l.value; natural = l.value }
        else if axis == 1, s.aspect > 0, l.kind == .fit { natural = b.size.x / s.aspect; least = natural }
        least = s.clamp(least, axis); natural = max(s.clamp(natural, axis), least)
        // That of a leaf comes with its height.
        if axis == 1, !isLeaf(i) { boxes[i].baseline = max(baseline, 0) + s.padding.top }
        if least != b.least[axis] || natural != b.natural[axis] || (axis == 1 && boxes[i].baseline != b.baseline) {
            boxes[i].least[axis] = least; boxes[i].natural[axis] = natural
            if b.parent >= 0, !s.isDetached {
                let p = boxes[b.parent], inset = p.style.inset(0)
                // A column is as wide as its widest. Where that is another one, before and after, only this one has another width.
                let isOne = axis == 0 && p.style.arrangement == .column && b.size.x >= 0
                    && max(b.natural.x, natural) + inset < p.natural.x && max(b.least.x, least) + inset < max(p.least.x, p.style.scrolls(0) ? .infinity : 0)
                boxes[b.parent].flags.insert(isOne ? .some : .stale)
            }
        }
    }

    /// Where the first child's writing starts, from the padding.
    private func firstLine(_ b: Box) -> Float {
        var c = b.first
        while c >= 0, boxes[c].style.isDetached { c = boxes[c].next }
        return c < 0 ? 0 : boxes[c].baseline
    }

    /// How wide each column of a table must be and would like to be. The result is in `shares`.
    private mutating func columnWishes(_ b: Box) {
        shares.removeAll(keepingCapacity: true)
        let n = Int(max(b.style.columns, 1))
        var c = b.first, k = 0
        while c >= 0 {
            let child = boxes[c]
            if !child.style.isDetached {
                if shares.count <= k { shares.append(Share(box: c, weight: 1, least: 0, most: 0, size: 0, isFixed: false)) }
                shares[k].least = max(shares[k].least, child.least.x.rounded(.up)); shares[k].most = max(shares[k].most, child.natural.x.rounded(.up))
                k = k &+ 1 == n ? 0 : k &+ 1
            }
            c = child.next
        }
    }

    // MARK: - Down

    /// Gives the children of a box their widths.
    mutating func shareWidth(_ i: Int32) {
        let b = boxes[i], s = b.style
        var room = max(b.size.x - s.inset(0), 0)
        if s.arrangement == .first { choose(i, room: room) }
        switch s.arrangement {
        case .row:
            share(i, 0, room: s.scrolls(0) ? max(room, b.natural.x - s.inset(0)) : room)
            for k in shares.indices { setWidth(shares[k].box, shares[k].size) }
        case .table:
            columnWishes(b)
            room -= Float(shares.count &- 1) * s.gap
            var wanted: Float = 0
            for e in shares { wanted += e.most }
            if wanted > room { level(room) }
            let widths = shares
            var c = b.first, k = 0
            while c >= 0 {
                if !boxes[c].style.isDetached {
                    // Whole points, so that nothing can be seen between cells that have a colour.
                    setWidth(c, wanted > room ? widths[k].size.rounded(.down) : widths[k].most)
                    k = k &+ 1 == widths.count ? 0 : k &+ 1
                }
                c = boxes[c].next
            }
        case .grid, .lanes:
            let n = columns(s, room)
            room = (room - Float(n &- 1) * s.gap) / Float(n)
            fallthrough
        default:
            let stretches = switch s.arrangement {
            case .grid, .lanes: true
            case .column: s.align == .stretch
            case .stack: s.justify == .stretch
            default: false
            }
            var c = b.first
            while c >= 0 {
                if !boxes[c].style.isDetached { setWidth(c, across(c, 0, room: room, stretches: stretches, isEndless: s.scrolls(0))) }
                c = boxes[c].next
            }
        }
    }

    /// Where a child of a column starts, by its width.
    private func off(_ c: Int32, in b: Box) -> Float {
        let left = max(b.size.x - b.style.inset(0), 0) - boxes[c].size.x, off = b.style.align == .center ? left / 2 : b.style.align == .end ? left : 0
        return b.style.scrolls(0) ? max(off, 0) : off
    }
    /// Gives one child of a column its width.
    mutating func setWidthAlone(_ c: Int32, in i: Int32) {
        let b = boxes[i], before = off(c, in: b) + boxes[c].size.x
        setWidth(c, across(c, 0, room: max(b.size.x - b.style.inset(0), 0), stretches: b.style.align == .stretch, isEndless: b.style.scrolls(0)))
        // If it is the one that reaches farthest, or was, the column has to look at the others as well.
        let after = off(c, in: b) + boxes[c].size.x
        if after != before, max(before, after) > b.extent.x - b.style.inset(0) - 0.01 { boxes[i].flags.insert(.place) }
    }
    /// Moves one child of a column to where its width wants it.
    mutating func putAcross(_ c: Int32, in i: Int32) {
        let b = boxes[i], off = off(c, in: b)
        let x = (b.isMirrored ? b.size.x - b.style.padding.start - off - boxes[c].size.x : b.style.padding.start + off) + boxes[c].style.shift.x
        set(c, origin: SIMD2(x, boxes[c].origin.y), height: boxes[c].size.y, in: i)
    }

    func columns(_ s: BoxStyle, _ room: Float) -> Int { max(1, Int(min((room + s.gap) / max(s.columnWidth + s.gap, 1), 10_000))) }

    /// How large a child is where it doesn't have to share.
    @inline(__always) func across(_ c: Int32, _ axis: Int, room: Float, stretches: Bool, isEndless: Bool) -> Float {
        let b = boxes[c], l = b.style.length(axis)
        switch l.kind {
        case .points: return b.style.clamp(l.value, axis)
        case .part: return b.style.clamp(l.value * room, axis)
        case .fill: return b.style.clamp(isEndless ? max(room, b.natural[axis]) : room, axis)
        case .fit:
            if stretches, axis == 0 || b.style.aspect == 0 { return b.style.clamp(room, axis) }
            // A column is as high as it needs to be, also where it doesn't fit. Only what scrolls gives way.
            return b.style.clamp(isEndless ? b.natural[axis] : min(b.natural[axis], max(room, axis == 1 ? b.least.y : 0)), axis)
        }
    }

    /// Shares a length among the children of a row or a column. The result is in `shares`.
    mutating func share(_ i: Int32, _ axis: Int, room: Float) {
        shares.removeAll(keepingCapacity: true)
        let s = boxes[i].style
        var fixed: Float = 0, wanted: Float = 0, hasFill = false, fillLeast: Float = 0
        var c = boxes[i].first
        while c >= 0 {
            let b = boxes[c], l = b.style.length(axis)
            if !b.style.isDetached {
                var e = Share(box: c, weight: 1, least: b.least[axis], most: b.natural[axis], size: b.natural[axis], isFixed: false)
                switch l.kind {
                case .points: e.size = b.style.clamp(l.value, axis); e.isFixed = true; fixed += e.size
                // Where it scrolls, that is a part of what can be seen at once.
                case .part: e.size = b.style.clamp(l.value * (s.scrolls(axis) ? max(boxes[i].size[axis] - s.inset(axis), 0) : room), axis); e.isFixed = true; fixed += e.size
                case .fit: wanted += e.size
                case .fill: e.weight = -l.value; e.most = b.style.maximum[axis]; hasFill = true; fillLeast += e.least
                }
                shares.append(e)
            }
            c = b.next
        }
        if shares.isEmpty { return }
        let left = room - Float(shares.count &- 1) * s.gap - fixed
        if wanted > left - fillLeast + 0.001 {
            // Too little: those that share what is left get the least they need, and the largest of the others give way first.
            for k in shares.indices where shares[k].weight < 0 || (shares[k].weight == 0) {
                shares[k].size = shares[k].least; shares[k].isFixed = true
            }
            level(left - fillLeast)
        } else if hasFill {
            for k in shares.indices {
                if shares[k].weight <= 0 { shares[k].weight = -shares[k].weight } else { shares[k].isFixed = true }
            }
            level(left - wanted)
        }
    }

    /// Finds the level at which all that aren't fixed take `total` together, each its weight times the level, between its least and its most.
    private mutating func level(_ total: Float) {
        var total = total
        while true {
            var weight: Float = 0
            for e in shares where !e.isFixed { weight += e.weight }
            if weight <= 0 {
                for k in shares.indices where !shares[k].isFixed { shares[k].size = shares[k].least }
                return
            }
            let l = max(total, 0) / weight
            var off: Float = 0
            for k in shares.indices where !shares[k].isFixed {
                let v = l * shares[k].weight
                shares[k].size = max(min(v, shares[k].most), shares[k].least)
                off += shares[k].size - v
            }
            if off.magnitude < 0.001 { return }
            // Those that took too much, or too little, stay as they are. The others share again.
            for k in shares.indices where !shares[k].isFixed {
                let d = shares[k].size - l * shares[k].weight
                if off > 0 ? d > 0 : d < 0 { shares[k].isFixed = true; total -= shares[k].size }
            }
        }
    }

    /// Gives the children of a box their heights and places.
    mutating func put(_ i: Int32) {
        let b = boxes[i], s = b.style
        let room = SIMD2(max(b.size.x - s.inset(0), 0), max(b.size.y - s.inset(1), 0))
        var extent = SIMD2<Float>(0, 0)
        boxes[i].flags.remove(.spills)
        switch s.arrangement {
        case .column, .row:
            let axis = s.arrangement == .row ? 0 : 1, other = 1 &- axis
            var used: Float = 0
            if axis == 1 {
                share(i, 1, room: s.scrolls(1) ? max(room.y, b.natural.y - s.inset(1)) : room.y)
                for k in shares.indices { used += shares[k].size }
            } else {
                shares.removeAll(keepingCapacity: true)
                var c = b.first
                while c >= 0 {
                    let child = boxes[c]
                    if !child.style.isDetached {
                        shares.append(Share(box: c, weight: 0, least: 0, most: 0, size: child.size.x, isFixed: true)); used += child.size.x
                    }
                    c = child.next
                }
            }
            if shares.isEmpty { boxes[i].extent = .zero; return }
            used += Float(shares.count &- 1) * s.gap
            var at: Float = 0, gap = s.gap
            let left = room[axis] - used
            if left > 0 {
                switch s.justify {
                case .center: at = left / 2
                case .end: at = left
                case .stretch: if shares.count > 1 { gap += left / Float(shares.count &- 1) }
                case .start, .baseline: break
                }
            }
            var line: Float = 0
            if axis == 0, s.align == .baseline { for e in shares { line = max(line, boxes[e.box].baseline) } }
            extent[axis] = used
            for e in shares {
                let c = e.box
                let size = axis == 1 ? boxes[c].size.x : across(c, 1, room: room.y, stretches: s.align == .stretch, isEndless: s.scrolls(1))
                var off: Float = 0
                switch s.align {
                case .center: off = (room[other] - size) / 2
                case .end: off = room[other] - size
                case .baseline: if axis == 0 { off = line - boxes[c].baseline }
                case .start, .stretch: break
                }
                if s.scrolls(other) { off = max(off, 0) }
                extent[other] = max(extent[other], off + size)
                if axis == 0 { place(c, at, off, height: size, b) } else { place(c, off, at, height: e.size, b) }
                at += e.size + gap
            }
        case .stack, .first:
            var c = b.first
            while c >= 0 {
                if boxes[c].isSkipped {
                    place(c, 0, 0, height: across(c, 1, room: room.y, stretches: false, isEndless: false), b)
                } else if !boxes[c].style.isDetached {
                    let h = across(c, 1, room: room.y, stretches: s.align == .stretch, isEndless: s.scrolls(1)), w = boxes[c].size.x
                    func off(_ a: Alignment, _ left: Float) -> Float { a == .center ? left / 2 : a == .end ? left : 0 }
                    place(c, off(s.justify, room.x - w), off(s.align, room.y - h), height: h, b)
                    extent = SIMD2(max(extent.x, w), max(extent.y, h))
                }
                c = boxes[c].next
            }
        case .flow, .grid, .table, .lanes: extent = SIMD2(room.x, lines(i, places: true))
        case .free, .leaf:
            extent = b.content
            var c = b.first
            while c >= 0 {
                let child = boxes[c]
                if !child.style.isDetached {
                    let h = across(c, 1, room: room.y, stretches: false, isEndless: true)
                    set(c, origin: child.style.place + child.style.shift, height: h, in: i)
                    extent = SIMD2(max(extent.x, child.style.place.x + child.size.x), max(extent.y, child.style.place.y + h))
                }
                c = child.next
            }
        }
        boxes[i].extent = extent + SIMD2(s.inset(0), s.inset(1))
    }

    /// Puts a child at a place that is counted from where reading starts.
    @inline(__always) private mutating func place(_ c: Int32, _ x: Float, _ y: Float, height: Float, _ parent: Box) {
        let p = parent.style.padding
        let left = parent.isMirrored ? parent.size.x - p.start - x - boxes[c].size.x : p.start + x
        set(c, origin: SIMD2(left, p.top + y) + boxes[c].style.shift, height: height, in: boxes[c].parent)
    }

    /// Puts each child into the lane that ends first. Returns how high the longest is.
    private mutating func lanes(_ i: Int32, places: Bool) -> Float {
        let b = boxes[i], s = b.style, room = max(b.size.x - s.inset(0), 0), n = columns(s, room)
        let column = (room - Float(n &- 1) * s.gap) / Float(n)
        // Less than this can't be told apart when one looks for what comes next.
        let near = column * 0.2
        var ends = [Float](repeating: 0, count: n), c = b.first
        while c >= 0 {
            let child = boxes[c]
            if !child.style.isDetached {
                let first = ends.min() ?? 0, k = ends.firstIndex { $0 <= first + near } ?? 0, h = child.style.clamp(child.natural.y, 1)
                if places { place(c, Float(k) * (column + s.gap), ends[k], height: h, b) }
                ends[k] += h + s.lineGap
            }
            c = child.next
        }
        return max((ends.max() ?? 0) - s.lineGap, 0)
    }

    /// Breaks the children of a flow or a grid into lines. Returns how high these are together.
    private mutating func lines(_ i: Int32, places: Bool) -> Float {
        if boxes[i].style.arrangement == .lanes { return lanes(i, places: places) }
        let b = boxes[i], s = b.style, room = max(b.size.x - s.inset(0), 0), isGrid = s.arrangement == .grid
        let isTable = s.arrangement == .table, n = isGrid ? columns(s, room) : isTable ? Int(max(s.columns, 1)) : Int.max
        let column = isGrid ? (room - Float(n &- 1) * s.gap) / Float(n) : 0
        var y: Float = 0, c = b.first
        while c >= 0 {
            // One line: who is on it, and how high it is.
            var x: Float = 0, high: Float = 0, k = 0, end = c
            while end >= 0, k < n {
                let child = boxes[end]
                if !child.style.isDetached {
                    if !isGrid, !isTable, k > 0, x + child.size.x > room + 0.01 { break }
                    x += child.size.x + s.gap; high = max(high, child.style.clamp(child.natural.y, 1)); k &+= 1
                }
                end = child.next
            }
            if places {
                let left = isGrid || isTable ? 0 : max(room - (x - s.gap), 0)
                x = s.justify == .center ? left / 2 : s.justify == .end ? left : 0
                while c != end {
                    let child = boxes[c]
                    if !child.style.isDetached {
                        let h = across(c, 1, room: high, stretches: s.align == .stretch, isEndless: false)
                        place(c, x, y + (s.align == .center ? (high - h) / 2 : s.align == .end ? high - h : 0), height: h, b)
                        x += (isGrid ? column : child.size.x) + s.gap
                    }
                    c = child.next
                }
            }
            c = end
            y += high + s.lineGap
        }
        return max(y - s.lineGap, 0)
    }
}
