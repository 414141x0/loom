// Loom/Ink.swift
// What a single element looks like.

import FontCore
import FontLayout
import LoomFoundation
import LoomLayout

extension DisplayList {
    mutating func add(_ i: Instance) { next.append(i.record) }

    /// Two corners in quarters of a pixel. What is farther away than numbers go ends there.
    func quarters(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> SIMD4<Int16> { SIMD4<Int16>(clamping: SIMD4(a.x, a.y, b.x, b.y) &* 4) }

    /// Adds what an element itself looks like, without what is in it. Returns whether something was too far away.
    mutating func paintOwn(_ n: Int32, at p: SIMD2<Int32>, _ size: SIMD2<Int32>, space: Int, _ tree: borrowing Tree) -> Bool {
        paintBox(n, at: p, size, space: space, tree)
        let pad = tree.boxes[n].style.padding, isMirrored = tree.boxes[n].isMirrored
        var from = p &+ view.pixels(SIMD2(isMirrored ? pad.end : pad.start, pad.top)), space = space, p = p
        // What is cut off is the content, and not the box with its shadow.
        if let s = tree.spaces[n], !s.isWhole, !s.place.scrolls { from = from &- p; p = .zero; space = SpaceRecord.number(ofSlot: Int(tree.spaces.slot(of: n))) }
        if let t = tree.texts[n] { return paintText(t, of: n, at: from, space: space, tree) }
        if tree.fields.has(n) { return paintField(n, at: from, space: space, tree) }
        if let a = tree.arts[n] {
            let to = p &+ size &- view.pixels(SIMD2(isMirrored ? pad.start : pad.end, pad.bottom))
            paintArt(a, of: n, at: from, to &- from, space: space, tree)
        }
        return false
    }

    /// What everything lies on. It has no holes, so that the picture before it doesn't have to be cleared.
    mutating func paintCanvas(_ tree: borrowing Tree) { add(Instance(.box, quarters(.zero, view.pixels(SIMD2(view.width, view.height))), tree.theme.canvas, space: 0)) }

    /// How round an element's corners are, in points. They are never rounder than a circle.
    func radius(of n: Int32, _ tree: borrowing Tree) -> Float {
        let size = tree.boxes[n].size, most = max(size.min() / 2, 0), own = tree.nodes[n].look.radius
        if own >= 0 { return min(own, most) }
        // Corners around the same point: the outer radius less the way between both.
        var at = tree.boxes[n].origin, p = tree.boxes[n].parent
        while p >= 0 {
            let outer = tree.nodes[p].look.radius
            if outer != 0 {
                let far = tree.boxes[p].size - at - size, gap = max(min(at.min(), far.min()), 0)
                return min(max(radius(of: p, tree) - gap, 2), most)
            }
            at += tree.boxes[p].origin; p = tree.boxes[p].parent
        }
        return min(8, most)
    }

    /// Adds the shadow, the glass and the colours that are behind the content.
    private mutating func paintBox(_ n: Int32, at p: SIMD2<Int32>, _ size: SIMD2<Int32>, space: Int, _ tree: borrowing Tree) {
        let look = tree.nodes[n].look, state = tree.nodes[n].state
        var p = p, size = size
        if look.bleeds {
            // A little farther than the window, so that the rim of the glass is only seen where something is beside it.
            let out = tree.bleeding(n), low = view.pixels(SIMD2(out.start, out.top)), high = view.pixels(SIMD2(out.end, out.bottom))
            p = p &- low; size = size &+ low &+ high
        }
        if look.isCircle { let d = min(size.x, size.y); p = p &+ (size &- SIMD2(d, d)) / 2; size = SIMD2(d, d) }
        let frame = quarters(p, p &+ size), radius = look.isCircle ? UInt16(min(Int(min(size.x, size.y)) &* 2, 60_000)) : view.quarters(self.radius(of: n, tree))

        if let s = look.shadow {
            let down = SIMD2(0, Int32((s.y * view.scale).rounded()))
            add(Instance(.shadow, quarters(p &+ down, p &+ size &+ down), s.color, space: space, radius: radius, blur: view.quarters(s.blur / 2)))
        }
        if let g = look.glass { paintGlass(g, of: n, frame, radius, space: space, tree) } else { glazier.panes[n] = nil }

        let fill = (state.contains(.pressed) ? look.pressFill : nil) ?? (state.contains(.hovered) ? look.hoverFill : nil) ?? look.fill
        let hasBorder = !look.border.isClear && look.borderWidth > 0
        if let below = look.fillBelow {
            add(Instance(.gradient, frame, fill, space: space, other: below.bits, radius: radius))
        } else if !fill.isClear || hasBorder || look.hoverFill != nil || look.pressFill != nil {
            // What shows the pointer always has its box, so that showing it takes as many instances as not showing it.
            let width = UInt8(min(view.quarters(look.borderWidth), 255))
            add(Instance(.box, frame, fill, space: space, other: hasBorder ? look.border.bits : 0, detail: width, radius: radius))
        }
        if state.contains(.ringed) {
            let d = Int32((3 * view.scale).rounded()), out = SIMD2(d, d), color = tree.theme(at: n).accent.opacity(0.6)
            let ring = quarters(p &- out, p &+ size &+ out), width = UInt8(min(view.quarters(2.5), 255))
            add(Instance(.box, ring, .clear, space: space, other: color.bits, detail: width, radius: radius &+ UInt16(d &* 4)))
        }
    }

    private mutating func paintGlass(
        _ g: Glass, of n: Int32, _ frame: SIMD4<Int16>, _ radius: UInt16, space: Int, _ tree: borrowing Tree
    ) {
        let state = tree.nodes[n].state, isDown = state.contains(.pressed)
        // Pressed glass goes down.
        let height = isDown ? min(g.height * 0.35, 1.5) : g.height
        if tree.merges(n) { if !glazier.panes.has(n) { glazier.panes[n] = () } } else { glazier.panes[n] = nil }
        var flags: Instance.GlassFlags = []
        flags.set(.floats, tree.nodes[n].flags.contains(.floats))
        flags.set(.isLit, state.contains(.hovered) && tree.nodes[n].look.hoverFill == nil)
        flags.set(.isDown, isDown); flags.set(.isHollow, height < 0)
        let kinds = UInt32(glazier.material(g)) | UInt32(truncatingIfNeeded: glazier.panes.slot(of: n) &+ 1) &<< 16
        add(Instance(.glass, frame, .white, space: space, other: kinds, detail: flags.rawValue, radius: radius, blur: view.quarters(height.magnitude)))
    }

    /// Shows how much there is, and where in it one is. Its space knows where it is itself.
    mutating func paintBar(_ n: Int32, space: Int, _ tree: borrowing Tree) {
        let size = view.pixels(SIMD2(6, Self.barLength(tree.boxes[n].size.y, of: tree.boxes[n].extent.y)))
        add(Instance(.box, quarters(.zero, size), tree.theme(at: n).text.opacity(0.4), space: space, radius: view.quarters(3)))
    }
    static func barLength(_ seen: Float, of all: Float) -> Float { max(seen * seen / max(all, 1), 24) }

    /// Adds a text, with what is behind and across its letters.
    private mutating func paintText(_ t: TextBlock, of n: Int32, at p: SIMD2<Int32>, space: Int, _ tree: borrowing Tree) -> Bool {
        let theme = tree.theme(at: n), ink = t.look.color ?? theme.text, view = view
        func box(_ r: LayoutRect, _ c: Color, wider: Float = 0, thick: Bool = false, radius: UInt16 = 0) -> Instance {
            let a = p &+ view.pixels(SIMD2(Float(r.x) - wider, Float(r.y))), b = p &+ view.pixels(SIMD2(Float(r.maxX) + wider, Float(r.maxY)))
            return Instance(.box, SIMD4<Int16>(clamping: SIMD4(a.x, a.y, b.x, thick ? max(b.y, a.y &+ 1) : b.y) &* 4), c, space: space, radius: radius)
        }
        for part in t.spans.parts where part.span.traits.contains(.code) && t.look.face.family != .monospaced {
            for var r in t.layout.selection(part.range) {
                // As high as its letters need, however far the lines are from each other.
                let high = Double(t.look.size) * 1.32, less = max(r.height - high, 0)
                r.y += less / 2; r.height -= less
                add(box(r, theme.text.opacity(0.08), radius: view.quarters(4)))
            }
        }
        if let chosen = tree.chosen[n] { for r in t.layout.selection(chosen) { add(box(r, theme.accent.opacity(0.28))) } }
        let isPartial = atlas.write(t.layout, at: p, ink, space: space, scale: view.scale, into: &next) { tag in
            t.spans.parts.indices.contains(tag - 1) ? t.spans.parts[tag - 1].color ?? ink : ink
        }
        var link = tree.boxes[n].first
        for (range, _) in t.spans.links {
            // It is always there, so that showing the pointer takes nothing but another colour.
            let isHot = link >= 0 && !tree.nodes[link].state.isDisjoint(with: [.hovered, .pressed])
            for d in t.layout.decoration(.underline, range) { add(box(d.frame, theme.accentText.opacity(isHot ? 1 : 0.35), thick: true)) }
            if link >= 0 { link = tree.boxes[link].next }
        }
        for part in t.spans.parts {
            if part.span.traits.contains(.struck) { for d in t.layout.decoration(.strikethrough, part.range) { add(box(d.frame, part.color ?? ink, thick: true)) } }
            if part.span.traits.contains(.underlined), part.span.link == nil { for d in t.layout.decoration(.underline, part.range) { add(box(d.frame, part.color ?? ink, thick: true)) } }
        }
        return isPartial
    }

    /// Adds a field's selection, text and caret.
    private mutating func paintField(_ n: Int32, at p: SIMD2<Int32>, space: Int, _ tree: borrowing Tree) -> Bool {
        guard let f = tree.fields[n] else { return false }
        let theme = tree.theme(at: n), isActive = tree.nodes[n].state.contains(.focused)
        let p = p &- view.pixels(SIMD2(f.shift(in: tree.boxes[n]), 0)), view = view
        func box(_ r: LayoutRect, _ c: Color, least: Int32 = 0) -> Instance {
            let a = p &+ view.pixels(SIMD2(Float(r.x), Float(r.y))), b = p &+ view.pixels(SIMD2(Float(r.maxX), Float(r.maxY)))
            return Instance(.box, SIMD4<Int16>(clamping: SIMD4(a.x, a.y, max(b.x, a.x &+ least), b.y) &* 4), c, space: space)
        }
        if isActive { for r in f.text.editor.selectedAreas { add(box(r, theme.accent.opacity(0.28))) } }
        let isPartial = atlas.write(f.text.editor.layout, at: p, f.look.color ?? theme.text, space: space, scale: view.scale, into: &next)
        // Dots under what is spelled wrong, as wide as they are high.
        for m in f.text.mistakes where m.upperBound <= f.text.editor.text.count {
            for d in f.text.editor.layout.decoration(.underline, m) {
                var x = Float(d.frame.x)
                while x < Float(d.frame.maxX) - 1 {
                    let a = p &+ view.pixels(SIMD2(x, Float(d.frame.y))), size = view.pixels(SIMD2(2, 2))
                    add(Instance(.box, SIMD4<Int16>(clamping: SIMD4(lowHalf: a, highHalf: a &+ size) &* 4), theme.danger, space: space, radius: view.quarters(1)))
                    x += 4
                }
            }
        }
        if isActive, f.text.editor.selection.isEmpty { add(box(f.text.editor.caret.frame, theme.accent, least: Int32(max(2 * view.scale, 1)))) }
        return isPartial
    }
}
