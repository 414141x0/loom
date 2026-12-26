// Loom/Events.swift
// Pointers, keys and what they lead to.

import FontLayout
import LoomFlow
import LoomLayout

struct Pointer {
    var hovered: Int32 = -1, pressed = NodeID(index: -1, generation: 0)
    var start = SIMD2<Float>(0, 0)
    var isDragging = false
}

public enum PointerPhase: Sendable {
    case moved, down, up, left
    /// The other button, or a finger that stays.
    case menu
}

extension UI {
    // MARK: - Pointers

    /// Whether what is pressed follows the pointer, as a slider does.
    public var isDragging: Bool { pointer.isDragging }

    /// Takes in what a pointer or a finger does, in points from the top left corner.
    public mutating func pointer(_ phase: PointerPhase, x: Float, y: Float, clicks: Int = 1, modifiers: Modifiers = []) {
        let p = SIMD2(x, y)
        switch phase {
        case .left: hover(-1)
        case .menu:
            if isAlive(pointer.pressed) { setState(pointer.pressed.index, .pressed, false) }
            pointer.pressed = NodeID(index: -1, generation: 0); pointer.isDragging = false
            closeOverlays(outside: p)
            var n = deepest(p) { _ in false }
            while n >= 0 {
                if let m = action(n)?.named.first(where: { $0.name == "menu" }) { return perform(m.body) }
                n = nodes[Int(n)].flags.contains(.isOverlay) ? -1 : boxes[n].parent
            }
        case .moved:
            if pointer.isDragging, isAlive(pointer.pressed) { return drag(.moved, p) }
            let n = target(p)
            hover(n)
            if isAlive(pointer.pressed) { setState(pointer.pressed.index, .pressed, n == pointer.pressed.index) }
        case .down:
            let n = target(p)
            closeOverlays(outside: p)
            showsFocus = false
            guard n >= 0, !nodes[Int(n)].state.contains(.disabled) else { focus(on: -1); return }
            pointer.pressed = id(n); pointer.start = p
            setState(n, .pressed, true)
            focus(on: nodes[Int(n)].flags.contains(.canFocus) ? n : -1)
            if nodes[Int(n)].field >= 0 { pointer.isDragging = true; return clickField(n, p, clicks, modifiers.contains(.shift)) }
            if action(n)?.drag != nil { pointer.isDragging = true; drag(.began, p) }
        case .up:
            let pressed = pointer.pressed, wasDragging = pointer.isDragging
            if wasDragging, isAlive(pressed) { drag(.ended, p) }
            pointer.pressed = NodeID(index: -1, generation: 0); pointer.isDragging = false
            guard isAlive(pressed) else { return }
            setState(pressed.index, .pressed, false)
            if !wasDragging, target(p) == pressed.index { press(pressed.index) }
        }
    }

    /// Scrolls what is under the pointer, or what is around that if it is at its end.
    public mutating func scroll(x: Float, y: Float, dx: Float, dy: Float) {
        var n = deepest(SIMD2(x, y), { !$0.scrolls.isEmpty })
        while n >= 0 {
            let k = Int(nodes[Int(n)].space)
            if k >= 0, !boxes[n].style.scrolls.isEmpty, let s = spaces.all[k] {
                let before = s.scroll
                scroll(k, to: before - SIMD2(Double(boxes[n].style.scrolls.contains(.horizontal) ? dx : 0), Double(boxes[n].style.scrolls.contains(.vertical) ? dy : 0)))
                if spaces.all[k]?.scroll != before { hover(target(SIMD2(x, y))); return }
            }
            n = boxes[n].parent
        }
    }

    /// Lets go of what was scrolled by a finger: it goes on by itself, slower and slower.
    /// - Parameter dy: How fast the finger was, in points a second.
    public mutating func fling(x: Float, y: Float, dy: Float) {
        var n = deepest(SIMD2(x, y), { !$0.scrolls.isEmpty })
        while n >= 0, !boxes[n].style.scrolls.contains(.vertical) || longestScroll(of: n).y == 0 { n = boxes[n].parent }
        guard n >= 0, let now = spaces.all[Int(nodes[Int(n)].space)]?.scroll else { return }
        // A spring without swing that starts at the right speed is nothing but friction.
        let friction = 0.325, k = Int(nodes[Int(n)].space), far = longestScroll(of: n).y, to = min(max(now.y - Double(dy) * friction, 0), far)
        if to == now.y { return }
        spaces.all[k]?.scroll.y = to; spaces.all[k]?.scrolled = time
        spaces.all[k]?.glide = Motion(spring: Spring(response: 2 * .pi * friction), start: time, value: now.y - to, speed: -Double(dy))
        needsSpaces = true
    }

    private mutating func drag(_ phase: Drag.Phase, _ p: SIMD2<Float>) {
        let n = pointer.pressed.index
        if nodes[Int(n)].field >= 0 { if phase == .moved { dragField(n, p) }; return }
        guard let body = action(n)?.drag else { return }
        let f = frame(of: n), d = p - pointer.start
        perform { body(Drag(phase: phase, x: p.x - f.x, y: p.y - f.y, width: f.width, height: f.height, dx: d.x, dy: d.y), &$0) }
    }

    private mutating func hover(_ n: Int32) {
        if pointer.hovered == n { return }
        if pointer.hovered >= 0, boxes.isUsed(pointer.hovered) { setState(pointer.hovered, .hovered, false) }
        pointer.hovered = n
        if n >= 0 { setState(n, .hovered, true) }
    }
    mutating func setState(_ n: Int32, _ s: NodeState, _ isOn: Bool) {
        if nodes[Int(n)].state.contains(s) == isOn { return }
        if isOn { nodes[Int(n)].state.insert(s) } else { nodes[Int(n)].state.remove(s) }
        if s == .focused { touch(n) }
        if s == .focused || nodes[Int(n)].look.hoverFill != nil || nodes[Int(n)].look.pressFill != nil || nodes[Int(n)].look.glass != nil { repaint(n) }
    }
    private mutating func closeOverlays(outside p: SIMD2<Float>) {
        guard let o = overlays.last, !frame(of: o).contains(p.x, p.y), let close = action(o)?.named.first(where: { $0.name == "close" }) else { return }
        perform(close.body)
    }

    func action(_ n: Int32) -> Actions? { let a = nodes[Int(n)].actions; return a < 0 ? nil : actions.all[Int(a)] }

    /// The element that takes what a pointer does at a place, or -1.
    func target(_ p: SIMD2<Float>) -> Int32 {
        var n = deepest(p) { _ in false }
        while n >= 0 {
            if nodes[Int(n)].field >= 0 { return n }
            if let a = action(n), a.press != nil || a.drag != nil { return n }
            if nodes[Int(n)].flags.contains(.isOverlay) { return -1 }
            n = boxes[n].parent
        }
        return -1
    }

    /// The innermost element at a place, of those on top. `isWanted` says which are wanted even though they don't show.
    func deepest(_ p: SIMD2<Float>, _ isWanted: (BoxStyle) -> Bool) -> Int32 {
        for o in overlays.reversed() where frame(of: o).contains(p.x, p.y) { return descend(o, SIMD2(p - boxes[o].origin), isWanted) ?? o }
        return descend(root, SIMD2(p), isWanted) ?? -1
    }
    /// - Parameter p: The place, from the corner of the element.
    private func descend(_ n: Int32, _ p: SIMD2<Double>, _ isWanted: (BoxStyle) -> Bool) -> Int32? {
        let i = Int(n), b = boxes[n], isInside = p.x >= 0 && p.y >= 0 && p.x < Double(b.size.x) && p.y < Double(b.size.y)
        var q = p
        if nodes[i].space >= 0, let s = spaces.all[Int(nodes[i].space)] {
            if s.clips, !isInside { return nil }
            if !s.isWhole { q += s.scroll }
        }
        var c = b.last
        while c >= 0 {
            if !boxes.isAway(c, q), !boxes[c].style.isDetached, !boxes[c].isSkipped, let found = descend(c, q - SIMD2(boxes[c].origin), isWanted) { return found }
            c = boxes[c].previous
        }
        guard isInside else { return nil }
        // What can't be seen lets through what is under it.
        let shows = nodes[i].actions >= 0 || nodes[i].text >= 0 || nodes[i].field >= 0 || nodes[i].art >= 0 || !nodes[i].look.fill.isClear || n == root
        return shows || isWanted(b.style) ? n : nil
    }

    // MARK: - Doing things

    mutating func perform(by author: Author = .person, _ body: (inout Edit) -> Void) { edit(by: author, body) }

    mutating func press(_ n: Int32, by author: Author = .person) {
        guard !nodes[Int(n)].state.contains(.disabled), let body = action(n)?.press else { return }
        let name = nodes[Int(n)].label
        perform(by: author) { $0.name = name; body(&$0) }
    }

    // MARK: - Keys

    mutating func focus(on n: Int32) {
        if focus.index == n, n < 0 || isAlive(focus) { return }
        if isAlive(focus) { setState(focus.index, .focused, false) }
        focus = n < 0 ? NodeID(index: -1, generation: 0) : id(n)
        if n >= 0 { setState(n, .focused, true); reveal(n) }
    }
    public var focused: NodeID? { isAlive(focus) ? focus : nil }

    /// Scrolls until an element is in sight.
    mutating func reveal(_ n: Int32) {
        var i = boxes[n].parent
        while i >= 0 {
            let k = Int(nodes[Int(i)].space)
            if k >= 0, let s = spaces.all[k], !s.isWhole {
                let f = frame(of: n), o = frame(of: i)
                if f.y < o.y { scroll(k, to: s.scroll + SIMD2(0, Double(f.y - o.y)), glides: true) }
                else if f.y + f.height > o.y + o.height { scroll(k, to: s.scroll + SIMD2(0, Double(min(f.y + f.height - o.y - o.height, f.y - o.y))), glides: true) }
            }
            i = boxes[i].parent
        }
    }

    /// The next element that takes keys, in the order in which they are read.
    public mutating func moveFocus(forward: Bool) {
        var all: [Int32] = [], pending = [overlays.last ?? root]
        while let n = pending.popLast() {
            if nodes[Int(n)].flags.contains(.canFocus), !nodes[Int(n)].state.contains(.disabled) { all.append(n) }
            var c = boxes[n].last
            while c >= 0 { if !boxes[c].style.isDetached, !boxes[c].isSkipped { pending.append(c) }; c = boxes[c].previous }
        }
        if all.isEmpty { return }
        showsFocus = true
        let now = isAlive(focus) ? all.firstIndex(of: focus.index) : nil
        let next = now.map { ($0 &+ (forward ? 1 : all.count &- 1)) % all.count } ?? (forward ? 0 : all.count &- 1)
        focus(on: all[next])
    }

    /// Takes in a key that isn't text for a field. Returns whether it did something.
    @discardableResult
    public mutating func key(_ k: KeyChord) -> Bool {
        if k.key == .tab { moveFocus(forward: !k.modifiers.contains(.shift)); return true }
        if k.key == .escape, let o = overlays.last, let close = action(o)?.named.first(where: { $0.name == "close" }) { perform(close.body); return true }
        // The innermost one that has these keys.
        for a in actions.all.indices.reversed() {
            guard let e = actions.all[a], e.key == k, let n = nodes.firstIndex(where: { $0.actions == Int32(a) }), boxes.isUsed(Int32(n)), isShown(Int32(n)) else { continue }
            press(Int32(n))
            return true
        }
        guard isAlive(focus) else { return false }
        let n = focus.index
        switch k.key {
        case .enter, .space:
            if nodes[Int(n)].field >= 0 || action(n)?.press == nil { return false }
            press(n)
        case .left, .right, .up, .down:
            guard nodes[Int(n)].role == .slider, let set = action(n)?.set, let v = Float(nodes[Int(n)].value) else { return false }
            let isUp = k.key == .up || (k.key == .right) != boxes[n].isMirrored && k.key != .down
            perform { set("\(v + (isUp ? 0.05 : -0.05))", &$0) }
        case .pageUp, .pageDown, .home, .end:
            var i = n
            while i >= 0, nodes[Int(i)].space < 0 || boxes[i].style.scrolls.isEmpty { i = boxes[i].parent }
            guard i >= 0, let s = spaces.all[Int(nodes[Int(i)].space)] else { return false }
            let page = Double(boxes[i].size.y) * 0.9, y = k.key == .home ? 0 : k.key == .end ? .infinity : s.scroll.y + (k.key == .pageUp ? -page : page)
            scroll(Int(nodes[Int(i)].space), to: SIMD2(s.scroll.x, y), glides: true)
        default: return false
        }
        return true
    }
}
