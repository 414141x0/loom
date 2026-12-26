// Loom/Painting.swift
// From elements to instances. What was painted before is kept, copied or moved.

import FontCore
public import FontDrawing
import FontGraphics
import FontLayout
import LoomFlow
import LoomLayout
import LoomLight

/// What was painted.
struct Painter: ~Copyable {
    var cache: GlyphCache
    /// All there is, in the order in which it is painted.
    var instances: [Instance.Record] = []
    /// Where the next list is made from this one.
    var next: [Instance.Record] = []
    /// Elements that look different.
    var waiting: [Int32] = []
    /// What has changed since the renderer asked.
    var changed: Range<Int>?
    var isFull = false
    /// Photos and drawings, on pages of their own after those of coloured glyphs.
    var photos = ImageAtlas(width: 2048, height: 2048, channels: 4, maximumPages: 4), photoSizes: [PhotoSize: ImageAtlas.Handle] = [:]
    static let glyphPages = 8

    init() {
        var o = GlyphCacheOptions()
        o.distancesAbove = 64; o.pageSize = 2048; o.maximumPages = Self.glyphPages
        cache = GlyphCache(o)
    }
    mutating func note(_ r: Range<Int>) { changed = changed.map { min($0.lowerBound, r.lowerBound)..<max($0.upperBound, r.upperBound) } ?? r }
}

/// Coordinates of an instance have 16 bits. Farther away than this from the corner of its space, nothing is painted.
private let reach: Int32 = 8000

private func record(_ kind: Instance.Kind, _ frame: SIMD4<Int16>, _ color: Color, space: Int, other: UInt32 = 0, source: SIMD4<UInt16> = .zero, detail: UInt8 = 0, radius: UInt16 = 0, blur: UInt16 = 0) -> Instance.Record {
    Instance(kind, frame, color, space: space, other: other, source: source, detail: detail, radius: radius, blur: blur).record
}

private func sprite(_ s: Sprite, _ color: Color, space: Int) -> Instance.Record {
    let q = SIMD4<Float>(s.frame.minX, s.frame.minY, s.frame.minX + s.frame.width, s.frame.minY + s.frame.height) * 4
    let kind: Instance.Kind, range: Float
    switch s.kind {
    case .mask: kind = .mask; range = 0
    case .distance(let r): kind = .distance; range = r
    case .color: kind = .picture; range = 0
    }
    return record(
        kind, SIMD4<Int16>(clamping: SIMD4<Int32>(q.rounded(.toNearestOrAwayFromZero))), color, space: space, other: range.bitPattern,
        source: SIMD4(UInt16(truncatingIfNeeded: s.source.x), UInt16(truncatingIfNeeded: s.source.y), UInt16(truncatingIfNeeded: s.source.width), UInt16(truncatingIfNeeded: s.source.height)),
        detail: UInt8(truncatingIfNeeded: s.page))
}

extension UI {
    @inline(__always) func pixels(_ p: SIMD2<Float>) -> SIMD2<Int32> {
        let v = (p * scale).rounded(.toNearestOrAwayFromZero)
        return SIMD2(Int32(min(max(v.x, -1e9), 1e9)), Int32(min(max(v.y, -1e9), 1e9)))
    }

    /// Brings the instances up to date.
    mutating func paint() {
        for n in boxes.takeMoved() where boxes.isUsed(n) {
            let b = boxes[n]
            if pixels(b.origin + b.size) &- pixels(b.origin) != nodes[Int(n)].paintedSize { repaint(n) }
            markPath(b.parent >= 0 ? b.parent : n)
            needsSpaces = true
        }
        if !needsPaint {
            // Most of the time, what looks different takes as many instances as before.
            for n in painter.waiting where boxes.isUsed(n) && nodes[Int(n)].flags.contains(.repaint) {
                // What can't be seen is painted when it can.
                if !isShown(n) { nodes[Int(n)].flags.remove(.repaint); continue }
                if patch(n) { nodes[Int(n)].flags.remove(.repaint) } else { needsPaint = true; break }
            }
        }
        if needsPaint {
            for n in painter.waiting where boxes.isUsed(n) { markPath(n) }
            rebuild()
            if painter.isFull {
                // The atlas has no more room. Without what isn't shown any more, there may be enough.
                painter.cache.nextFrame(); painter.photos.nextFrame()
                repaintAll()
                rebuild()
            }
            needsPaint = false
        }
        painter.waiting.removeAll(keepingCapacity: true)
    }

    private mutating func rebuild() {
        painter.isFull = false
        painter.next.removeAll(keepingCapacity: true)
        let before = work.painted
        // Everything lies over the sky.
        painter.next.append(record(.sky, quarters(.zero, pixels(SIMD2(width, height))), .white, space: 0))
        emit(root, at: .zero, was: .zero, from: 1, base: 1, space: 0, force: false)
        for o in overlays { emit(o, at: .zero, was: .zero, from: 1, base: 1, space: 0, force: false) }
        work.copied &+= painter.next.count &- (work.painted &- before)
        swap(&painter.instances, &painter.next)
        // The renderer compares: what is the same doesn't have to go to the GPU again.
        let n = min(painter.instances.count, painter.next.count)
        var a = 0
        while a < n, painter.instances[a] == painter.next[a] { a &+= 1 }
        var b = painter.instances.count
        if b == painter.next.count { while b > a, painter.instances[b &- 1] == painter.next[b &- 1] { b &-= 1 } }
        if a < b { painter.note(a..<b) }
    }

    /// Puts an element and what is in it into the new list.
    /// - Parameters:
    ///   - at: Where its parent is now, in pixels of the space.
    ///   - was: Where its parent was when it was painted.
    ///   - from: Where the instances of its parent began in the old list.
    ///   - base: Where they begin now.
    /// - Returns: Whether something was left out because it is too far away.
    @discardableResult
    private mutating func emit(_ n: Int32, at: SIMD2<Int32>, was: SIMD2<Int32>, from: Int, base: Int, space: Int, force: Bool) -> Bool {
        let i = Int(n), b = boxes[n], place = pixels(b.origin), first = painter.next.count, old = from &+ Int(nodes[i].start), flags = nodes[i].flags
        let force = force || !flags.isDisjoint(with: [.force, .isNew])
        var here = at &+ place, there = was &+ nodes[i].painted
        let isSame = here == there
        nodes[i].start = Int32(truncatingIfNeeded: first &- base); nodes[i].painted = place
        if !force, flags.isDisjoint(with: [.repaint, .path]), isSame || !flags.contains(.isPartial) {
            copy(old..<old &+ Int(nodes[i].total), by: here &- there, space: space)
            return flags.contains(.isPartial)
        }
        nodes[i].flags.subtract([.repaint, .path, .force, .isNew])
        let size = pixels(b.origin + b.size) &- place
        nodes[i].paintedSize = size
        // Nothing of what is this far away can be seen.
        if any(here .> reach) || any(here &+ size .< -reach) {
            nodes[i].own = 0; nodes[i].total = 0
            nodes[i].flags.insert([.isPartial, .force])
            return true
        }
        var isPartial = false, inside = space
        let slot = Int(nodes[i].space), whole = slot >= 0 && spaces.all[slot]?.isWhole == true
        if whole { here = .zero; there = .zero; inside = slot &* 2 &+ 1 }
        if force || flags.contains(.repaint) || (flags.contains(.isPartial) && !isSame) {
            isPartial = own(n, at: here, size, space: inside)
            work.painted &+= painter.next.count &- first
        } else { copy(old..<old &+ Int(nodes[i].own), by: here &- there, space: inside); isPartial = flags.contains(.isPartial) }
        nodes[i].own = Int32(truncatingIfNeeded: painter.next.count &- first)
        if slot >= 0, !whole, let s = spaces.all[slot] { here = .zero &- s.anchor; there = here; inside = slot &* 2 &+ 1 }
        var c = b.first
        while c >= 0 {
            if !boxes[c].style.isDetached, !boxes[c].isSkipped, emit(c, at: here, was: there, from: old, base: first, space: inside, force: force) { isPartial = true }
            c = boxes[c].next
        }
        if slot >= 0, b.style.scrolls.contains(.vertical), b.extent.y > b.size.y + 0.5 { bar(n, b, space: slot &* 2 &+ 2) }
        nodes[i].total = Int32(truncatingIfNeeded: painter.next.count &- first)
        if isPartial { nodes[i].flags.insert(.isPartial) } else { nodes[i].flags.remove(.isPartial) }
        // Those in a space of their own stay there when this one moves.
        return slot >= 0 ? false : isPartial
    }

    private mutating func copy(_ r: Range<Int>, by d: SIMD2<Int32>, space: Int) {
        if r.isEmpty { return }
        let start = painter.next.count
        painter.next.append(contentsOf: painter.instances[r])
        if d == .zero { return }
        let x = UInt16(truncatingIfNeeded: d.x &* 4), y = UInt16(truncatingIfNeeded: d.y &* 4), move = Instance.Record(x, y, x, y, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        let s = UInt16(truncatingIfNeeded: space)
        for k in start..<painter.next.count where painter.next[k][12] == s { painter.next[k] &+= move }
    }

    /// Paints an element where it was, if that takes as many instances as before.
    private mutating func patch(_ n: Int32) -> Bool {
        let i = Int(n), b = boxes[n]
        if !nodes[i].flags.isDisjoint(with: [.isNew, .force, .path]) { return false }
        // Where it is follows from where those around it are.
        var at = SIMD2<Int32>(0, 0), start = 1, space = 0, k = n, isInside = true
        while k >= 0 {
            start &+= Int(nodes[Int(k)].start)
            let slot = Int(nodes[Int(k)].space)
            if isInside, slot >= 0, let s = spaces.all[slot] {
                if s.isWhole { space = slot &* 2 &+ 1; isInside = false } else if k != n { at = at &- s.anchor; space = slot &* 2 &+ 1; isInside = false }
            }
            if isInside { at = at &+ nodes[Int(k)].painted }
            if nodes[Int(k)].flags.contains(.isOverlay) { break }
            k = boxes[k].parent
        }
        painter.next.removeAll(keepingCapacity: true)
        let size = pixels(b.origin + b.size) &- pixels(b.origin)
        let isPartial = own(n, at: at, size, space: space)
        if painter.isFull || painter.next.count != Int(nodes[i].own) || isPartial != nodes[i].flags.contains(.isPartial) { return false }
        for (k, e) in painter.next.enumerated() { painter.instances[start &+ k] = e }
        work.painted &+= painter.next.count
        if !painter.next.isEmpty { painter.note(start..<start &+ painter.next.count) }
        return true
    }

    // MARK: - One element

    /// Adds what an element itself looks like. Returns whether something was too far away.
    private mutating func own(_ n: Int32, at p: SIMD2<Int32>, _ size: SIMD2<Int32>, space: Int) -> Bool {
        let i = Int(n), l = nodes[i].look, state = nodes[i].state, box = (p, size)
        var p = p, size = size
        if l.isCircle { let d = min(size.x, size.y); p = p &+ (size &- SIMD2(d, d)) / 2; size = SIMD2(d, d) }
        let frame = quarters(p, p &+ size), radius = UInt16(min(l.radius * scale * 4, Float(min(size.x, size.y)) * 2, 60_000))
        if let s = l.shadow {
            let y = Int32((s.y * scale).rounded())
            painter.next.append(record(.shadow, quarters(p &+ SIMD2(0, y), p &+ size &+ SIMD2(0, y)), s.color, space: space, radius: radius, blur: UInt16(min(s.blur * scale * 4 / 2, 60_000))))
        }
        var fill = l.fill
        if state.contains(.pressed), let f = l.pressFill { fill = f } else if state.contains(.hovered), let f = l.hoverFill { fill = f }
        if let g = l.glass {
            // Pressed glass goes down.
            let isDown = state.contains(.pressed), h = isDown ? min(g.height * 0.35, 1.5) : g.height, p = cluster(of: n)
            let merges = p >= 0 && nodes[Int(p)].look.reach > 0
            if merges, nodes[i].pane < 0 { nodes[i].pane = glazier.panes.add(n) } else if !merges, nodes[i].pane >= 0 { glazier.panes.remove(nodes[i].pane); nodes[i].pane = -1 }
            if merges { needsSpaces = true }
            let flags: UInt8 = (nodes[i].flags.contains(.floats) ? 1 : 0) | (state.contains(.hovered) && l.hoverFill == nil ? 2 : 0) | (isDown ? 4 : 0) | (h < 0 ? 8 : 0)
            let material = UInt32(glazier.material(g, isLight: glazier.hasLightInk(g, isDay: daylight.isDay)))
            painter.next.append(record(.glass, frame, .white, space: space, other: material | UInt32(truncatingIfNeeded: nodes[i].pane &+ 1) &<< 16, detail: flags, radius: radius, blur: UInt16(min(h.magnitude * scale * 4, 60_000))))
        }
        if let below = l.fillBelow { painter.next.append(record(.gradient, frame, fill, space: space, other: below.bits, radius: radius)) }
        else if !fill.isClear || !(l.border.isClear || l.borderWidth == 0) || l.hoverFill != nil || l.pressFill != nil {
            // An element that shows the pointer always has its box, so that showing it is a patch.
            painter.next.append(record(.box, frame, fill, space: space, other: l.borderWidth == 0 ? 0 : l.border.bits, detail: UInt8(min(l.borderWidth * scale * 4, 255)), radius: radius))
        }
        if state.contains(.focused), showsFocus {
            let d = Int32((3 * scale).rounded()), t = inks(n)
            painter.next.append(record(.box, quarters(p &- SIMD2(d, d), p &+ size &+ SIMD2(d, d)), .clear, space: space, other: t.accent.opacity(0.6).bits, detail: UInt8(min(2.5 * scale * 4, 255)), radius: radius &+ UInt16(d &* 4)))
        }
        (p, size) = box
        let pad = boxes[n].style.padding, text = p &+ pixels(SIMD2(boxes[n].isMirrored ? pad.end : pad.start, pad.top))
        if nodes[i].field >= 0 { return paintField(n, at: text, space: space) }
        if nodes[i].art >= 0 {
            let inside = p &+ size &- pixels(SIMD2(boxes[n].isMirrored ? pad.start : pad.end, pad.bottom)) &- text
            paintArt(n, at: text, inside, space: space)
            return false
        }
        guard nodes[i].text >= 0, let block = texts.all[Int(nodes[i].text)] else { return false }
        return glyphs(block.layout, at: text, block.look.color ?? .black, space: space)
    }

    /// Adds a text. Returns whether some of it was too far away.
    mutating func glyphs(_ layout: TextLayout, at p: SIMD2<Int32>, _ color: Color, space: Int) -> Bool {
        let c = SIMD4<UInt32>(color.bits, color.bits &>> 8, color.bits &>> 16, color.bits &>> 24) & 0xFF
        let ink = SIMD4<Float>(c) / 255
        var isPartial = false, list = painter.next
        painter.next = []
        let limit = Float(reach)
        let isDone = painter.cache.forEachSprite(of: layout, at: LayoutPoint(x: Double(p.x), y: Double(p.y)), scale: scale, color: { _ in ink }) { s in
            let f = s.frame
            if f.minX > limit || f.minY > limit || f.minX + f.width < -limit || f.minY + f.height < -limit { isPartial = true; return }
            list.append(sprite(s, color, space: space))
        }
        painter.next = list
        if !isDone { painter.isFull = true }
        return isPartial
    }

    mutating func add(_ s: Sprite, _ color: Color, space: Int) { painter.next.append(sprite(s, color, space: space)) }

    /// The colours around an element.
    func inks(_ n: Int32) -> Theme {
        let t = parts.all[Int(nodes[Int(root)].part)]?.surroundings.theme ?? Theme(isLight: false, accent: .black, danger: .black)
        return Theme(isLight: nodes[Int(n)].flags.contains(.hasLightInk), accent: t.accent, danger: t.danger)
    }

    /// Two corners in quarters of a pixel. What is farther away than numbers go ends there.
    func quarters(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD4<Int16> { SIMD4<Int16>(clamping: SIMD4(a.x, a.y, b.x, b.y) &* 4) }

    /// Shows how much there is, and where in it one is. Where it is, its space knows.
    private mutating func bar(_ n: Int32, _ b: Boxes.Box, space: Int) {
        let w = pixels(SIMD2(6, max(b.size.y * b.size.y / b.extent.y, 24)))
        painter.next.append(record(.box, quarters(.zero, w), inks(n).text.opacity(0.4), space: space, radius: UInt16(min(3 * scale * 4, 60_000))))
    }
}

// MARK: - Spaces

/// Something that moves or shows as one, with all that is in it.
struct Space {
    let node: Int32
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
    /// The same for how much of it can be seen through.
    var fade: Motion?
    /// The same for scrolling that was asked for.
    var glide: Motion?
    /// When it was scrolled last.
    var scrolled = -10.0
}

extension UI {
    /// Whether something moves by itself, so that there has to be another frame.
    public var isMoving: Bool { moves }

    /// Works out where spaces are. Returns the table for the shader.
    mutating func placeSpaces() {
        let count = spaces.all.count &* 2 &+ 1
        var known = [Bool](repeating: false, count: spaces.all.count)
        if records.count != count { records = [SpaceRecord](repeating: SpaceRecord(), count: count) }
        records[0] = SpaceRecord()
        moves = false
        for k in spaces.all.indices where spaces.all[k] != nil { place(k, &known) }
    }

    private mutating func place(_ k: Int, _ known: inout [Bool]) {
        if known[k] { return }
        known[k] = true
        guard var s = spaces.all[k] else { return }
        // The place of the element in the space around it.
        var at = nodes[Int(s.node)].painted, i = nodes[Int(s.node)].flags.contains(.isOverlay) ? -1 : boxes[s.node].parent, outer = SpaceRecord()
        while i >= 0 {
            let o = Int(nodes[Int(i)].space)
            if o >= 0, let around = spaces.all[o] {
                place(o, &known)
                outer = records[o &* 2 &+ 1]
                if !around.isWhole { at = at &- around.anchor }
                break
            }
            at = at &+ nodes[Int(i)].painted
            if nodes[Int(i)].flags.contains(.isOverlay) { break }
            i = boxes[i].parent
        }
        var r = SpaceRecord()
        let b = boxes[s.node]
        var corner = outer.offset + SIMD2<Float>(at) * outer.scale
        func still(_ m: inout Motion?, within limit: Double = 0.1) -> Double {
            guard let now = m else { return 0 }
            if now.isDone(time, within: limit) { m = nil; return 0 }
            moves = true
            return now.at(time).value
        }
        if s.x != nil || s.y != nil { corner += (SIMD2(Float(still(&s.x)), Float(still(&s.y))) * scale).rounded(.toNearestOrAwayFromZero) }
        r.scale = outer.scale; r.opacity = outer.opacity * (s.fade == nil ? s.opacity : min(max(s.opacity + Float(still(&s.fade, within: 0.004)), 0), 1)); r.clip = outer.clip; r.radius = outer.radius
        r.offset = corner
        if s.clips {
            let end = corner + SIMD2<Float>(pixels(b.size)) * outer.scale
            r.clip = SIMD4(max(outer.clip.x, corner.x), max(outer.clip.y, corner.y), min(outer.clip.z, end.x), min(outer.clip.w, end.y))
            if nodes[Int(s.node)].look.radius > 0 { r.radius = nodes[Int(s.node)].look.radius * scale }
        }
        var bar = outer
        if !s.isWhole {
            let far = longestScroll(of: s.node)
            s.scroll = pointwiseMin(pointwiseMax(s.scroll, .zero), far)
            var scroll = s.scroll
            if s.glide != nil { scroll.y += still(&s.glide) }
            let q = (scroll * Double(scale)).rounded(.toNearestOrAwayFromZero), p = SIMD2<Int32>(clamping: SIMD2<Int64>(q))
            r.offset = corner - SIMD2<Float>(p &- s.anchor)
            // Before places in it get too large, they are counted from somewhere else.
            let d = p &- s.anchor
            if d.x.magnitude > 4096 || d.y.magnitude > 4096 {
                s.anchor = SIMD2((p.x + 2048) & ~4095, (p.y + 2048) & ~4095)
                nodes[Int(s.node)].flags.insert(.force); markPath(s.node)
            }
            let age = time - s.scrolled, high = max(b.size.y * b.size.y / max(b.extent.y, 1), 24)
            bar.opacity = outer.opacity * Float(min(max(1.4 - age, 0) / 0.3, 1))
            if bar.opacity > 0 { moves = true }
            let along = far.y > 0 ? Float(scroll.y / far.y) * (b.size.y - high - 4) + 2 : 0
            bar.offset = (corner + SIMD2(b.isMirrored ? 2 : b.size.x - 8, along) * scale).rounded(.toNearestOrAwayFromZero)
        }
        records[k &* 2 &+ 1] = r; records[k &* 2 &+ 2] = bar
        spaces.all[k] = s
    }

    /// How far the content of an element can be scrolled.
    func longestScroll(of n: Int32) -> SIMD2<Double> {
        let b = boxes[n], l = nodes[Int(n)].list
        var size = SIMD2<Double>(b.extent)
        // The sum of many rows is more exact than their box.
        if l >= 0, let l = lists.all[Int(l)] { size.y = l.heights.total + Double(b.style.padding.top + b.style.padding.bottom) }
        return pointwiseMax(size - SIMD2<Double>(b.size), .zero)
    }

    mutating func scroll(_ k: Int, to p: SIMD2<Double>, glides: Bool = false) {
        guard let s = spaces.all[k] else { return }
        let far = longestScroll(of: s.node), to = pointwiseMin(pointwiseMax(p, .zero), far)
        if to == s.scroll { return }
        if glides { spaces.all[k]?.glide = (s.glide ?? Motion(spring: .smooth, start: time, value: 0, speed: 0)).moved(by: s.scroll.y - to.y, at: time) } else { spaces.all[k]?.glide = nil }
        spaces.all[k]?.scroll = to
        spaces.all[k]?.scrolled = time
        needsSpaces = true
    }

    // MARK: - For renderers

    /// Everything to be painted, in that order.
    public var instances: [Instance.Record] { painter.instances }
    /// Where the spaces of the instances are.
    public var spaceWords: [SpaceRecord.Words] { records.map { $0.words } }
    /// The light, all kinds of glass, and glass that runs together, as the shader reads them. `materials` and `panes` say where these begin.
    public var lightWords: (all: [SIMD4<Float>], materials: Int, panes: Int) { glazier.words }
    /// For each picture of what is behind floating glass, how many instances are in it. Few interfaces need one, and hardly any more than two.
    public var frosts: [Int] { glazier.frosts }
    /// Which instances are others than when this was called last.
    public mutating func takeChangedInstances() -> Range<Int>? { let c = painter.changed; painter.changed = nil; return c }
    /// Pictures of glyphs that are new.
    public mutating func takeAtlasChanges(_ body: (_ isColor: Bool, _ page: Int, _ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Void) {
        painter.cache.takeChanges { body($0, $1, $2.x, $2.y, $2.width, $2.height) }
        for i in 0..<painter.photos.pageCount { if let r = painter.photos.takeChanges(ofPage: i) { body(true, Painter.glyphPages &+ i, r.x, r.y, r.width, r.height) } }
    }
    public func withAtlasPage(_ page: Int, isColor: Bool, _ body: (Span<UInt8>) -> Void) {
        if isColor, page >= Painter.glyphPages { painter.photos.withPage(page &- Painter.glyphPages, body) } else if isColor { painter.cache.colors.withPage(page, body) } else { painter.cache.masks.withPage(page, body) }
    }
    public var atlasSize: Int { painter.cache.options.pageSize }
}
