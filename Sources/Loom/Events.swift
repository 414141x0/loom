// Loom/Events.swift
// Pointers, keys and what they lead to.

import LoomFlow
import LoomFoundation
import LoomLayout

/// What a pointer or a finger does.
public enum PointerPhase: Sendable {
    case moved, down, up, left
    /// The other button, or a finger that stays.
    case menu
}

/// A key that does something other than write.
public enum Key: Equatable, Hashable, Sendable {
    case character(UInt32), enter, escape, tab, space, up, down, left, right, pageUp, pageDown, home, end, delete
}
/// Keys that are held while another one is pressed.
public struct Modifiers: OptionSet, Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let command = Modifiers(rawValue: 1), shift = Modifiers(rawValue: 2), option = Modifiers(rawValue: 4), control = Modifiers(rawValue: 8)
}
/// Keys that are pressed together.
public struct KeyChord: Equatable, Hashable, Sendable {
    public var key: Key, modifiers: Modifiers
    public init(_ key: Key, _ modifiers: Modifiers = []) { self.key = key; self.modifiers = modifiers }
    public static func command(_ c: Unicode.Scalar, _ more: Modifiers = []) -> KeyChord { KeyChord(.character(c.value), more.union(.command)) }
}

/// What a pointer is doing.
struct Pointer {
    var hovered: Int32 = -1, pressed = NodeID.none
    var start = SIMD2<Float>(0, 0)
    /// Whether what is pressed follows it.
    var isDragging = false
}

extension UI {
    // MARK: - Pointers

    /// Whether what is pressed follows the pointer, as a slider does.
    public var isDragging: Bool { pointer.isDragging }

    /// Takes in what a pointer or a finger does, in points from the top left corner.
    public mutating func pointer(_ phase: PointerPhase, x: Float, y: Float, clicks: Int = 1, modifiers: Modifiers = []) {
        let p = SIMD2(x, y)
        switch phase {
        case .moved:
            if pointer.isDragging, tree.isAlive(pointer.pressed) { return drag(.moved, p) }
            let n = target(at: p)
            hover(n)
            if tree.isAlive(pointer.pressed) { setState(pointer.pressed.index, .pressed, n == pointer.pressed.index) }
        case .left: hover(-1)
        case .down:
            let n = target(at: p)
            closeOverlay(ifOutside: p)
            guard n >= 0, !tree.nodes[n].state.contains(.disabled) else { return focus(on: -1) }
            pointer.pressed = tree.id(n); pointer.start = p
            setState(n, .pressed, true)
            focus(on: tree.nodes[n].flags.contains(.canFocus) ? n : -1)
            pointer.isDragging = tree.fields.has(n) || tree.actions[n]?.drag != nil
            if tree.fields.has(n) { point(at: p, in: n, clicks: clicks, isExtending: modifiers.contains(.shift)) }
            else if pointer.isDragging { drag(.began, p) }
        case .up:
            if pointer.isDragging, tree.isAlive(pointer.pressed) { drag(.ended, p) }
            let wasDragging = pointer.isDragging, n = letGo()
            if n >= 0, !wasDragging, target(at: p) == n { press(n) }
        case .menu:
            letGo()
            closeOverlay(ifOutside: p)
            var n = tree.deepest(at: p)
            while n >= 0 {
                if let open = tree.actions[n]?[Actions.menu] { return edit(open) }
                n = tree.nodes[n].flags.contains(.isOverlay) ? -1 : tree.boxes[n].parent
            }
        }
    }

    /// Ends whatever the pointer does. Returns what was pressed, or -1.
    @discardableResult
    private mutating func letGo() -> Int32 {
        let id = pointer.pressed
        pointer.pressed = .none; pointer.isDragging = false
        if !tree.isAlive(id) { return -1 }
        setState(id.index, .pressed, false)
        return id.index
    }

    private mutating func drag(_ phase: Drag.Phase, _ p: SIMD2<Float>) {
        let n = pointer.pressed.index
        if tree.fields.has(n) { if phase == .moved { point(at: p, in: n) }; return }
        guard let body = tree.actions[n]?.drag else { return }
        let f = tree.frame(of: n), d = p - pointer.start
        edit { body(Drag(phase: phase, x: p.x - f.x, y: p.y - f.y, width: f.width, height: f.height, dx: d.x, dy: d.y), &$0) }
    }

    private mutating func hover(_ n: Int32) {
        let old = pointer.hovered
        if old == n { return }
        pointer.hovered = n
        if old >= 0, tree.boxes.isUsed(old) { setState(old, .hovered, false) }
        if n >= 0 { setState(n, .hovered, true) }
    }
    private mutating func setState(_ n: Int32, _ s: NodeState, _ isOn: Bool) {
        if tree.nodes[n].state.isSuperset(of: s) == isOn { return }
        tree.nodes[n].state.set(s, isOn)
        let look = tree.nodes[n].look, isFocus = s.contains(.focused)
        if isFocus { tree.touch(n) }
        if isFocus || look.hoverFill != nil || look.pressFill != nil || look.glass != nil { tree.repaint(n) }
    }
    private mutating func closeOverlay(ifOutside p: SIMD2<Float>? = nil) {
        guard let o = tree.overlays.last, let close = tree.actions[o]?[Actions.close] else { return }
        if let p, tree.frame(of: o).contains(p.x, p.y) { return }
        edit(close)
    }

    /// The element that takes what a pointer does at a place, or -1.
    func target(at p: SIMD2<Float>) -> Int32 {
        var n = tree.deepest(at: p)
        while n >= 0 {
            if tree.fields.has(n) { return n }
            if let a = tree.actions[n], a.press != nil || a.drag != nil { return n }
            if tree.nodes[n].flags.contains(.isOverlay) { return -1 }
            n = tree.boxes[n].parent
        }
        return -1
    }

    // MARK: - Scrolling

    /// Scrolls what is under the pointer, or what is around that if it is at its end.
    public mutating func scroll(x: Float, y: Float, dx: Float, dy: Float) {
        let p = SIMD2(x, y)
        var n = tree.deepest(at: p) { !$0.scrolls.isEmpty }
        while n >= 0 {
            let axes = tree.boxes[n].style.scrolls
            let d = SIMD2(axes.contains(.horizontal) ? Double(dx) : 0, axes.contains(.vertical) ? Double(dy) : 0)
            if !axes.isEmpty, tree.scroll(n, to: tree.scroll(of: n) - d, at: time) { return hover(target(at: p)) }
            n = tree.boxes[n].parent
        }
    }

    /// Lets go of what was scrolled by a finger: it goes on by itself, slower and slower.
    /// - Parameter dy: How fast the finger was, in points a second.
    public mutating func fling(x: Float, y: Float, dy: Float) {
        var n = tree.deepest(at: SIMD2(x, y)) { !$0.scrolls.isEmpty }
        while n >= 0, !tree.boxes[n].style.scrolls.contains(.vertical) || tree.longestScroll(of: n).y == 0 { n = tree.boxes[n].parent }
        if n < 0 { return }
        // A spring without swing that starts at the right speed is nothing but friction.
        let friction = 0.325, now = time, from = tree.scroll(of: n), to = SIMD2(from.x, from.y - Double(dy) * friction)
        guard tree.scroll(n, to: to, at: now) else { return }
        let way = from.y - tree.scroll(of: n).y
        tree.spaces[n]?.glide = Motion(spring: Spring(response: 2 * .pi * friction), start: now, value: way, speed: -Double(dy))
    }

    /// Scrolls until an element is in sight.
    private mutating func reveal(_ n: Int32) {
        var i = tree.boxes[n].parent
        while i >= 0 {
            if !tree.boxes[i].style.scrolls.isEmpty {
                let f = tree.frame(of: n), o = tree.frame(of: i), now = tree.scroll(of: i), below = f.y + f.height - o.y - o.height
                let d = f.y < o.y ? f.y - o.y : below > 0 ? min(below, f.y - o.y) : 0
                if d != 0 { tree.scroll(i, to: now + SIMD2(0, Double(d)), glides: true, at: time) }
            }
            i = tree.boxes[i].parent
        }
    }

    // MARK: - Keys

    mutating func focus(on n: Int32, isRinged: Bool = false) {
        let ring: NodeState = [.focused, .ringed]
        if tree.isAlive(focus) {
            if focus.index == n { return setState(n, isRinged ? ring : .focused, true) }
            setState(focus.index, .focused, false); setState(focus.index, .ringed, false)
        }
        focus = n < 0 ? .none : tree.id(n)
        if n >= 0 { setState(n, isRinged ? ring : .focused, true); reveal(n) }
    }
    /// The element that gets keys.
    public var focused: NodeID? { tree.isAlive(focus) ? focus : nil }

    /// Goes to the next element that takes keys, in the order in which they are read.
    public mutating func moveFocus(forward: Bool) {
        var all: [Int32] = [], pending = [tree.overlays.last ?? tree.root]
        while let n = pending.popLast() {
            if tree.nodes[n].flags.contains(.canFocus), !tree.nodes[n].state.contains(.disabled) { all.append(n) }
            var c = tree.boxes[n].last
            while c >= 0 { if !tree.boxes[c].style.isDetached, !tree.boxes[c].isSkipped { pending.append(c) }; c = tree.boxes[c].previous }
        }
        if all.isEmpty { return }
        let now = tree.isAlive(focus) ? all.firstIndex(of: focus.index) : nil
        let next = now.map { ($0 &+ (forward ? 1 : all.count &- 1)) % all.count } ?? (forward ? 0 : all.count &- 1)
        focus(on: all[next], isRinged: true)
    }

    /// Takes in a key that isn't text for a field. Returns whether it did something.
    @discardableResult
    public mutating func key(_ k: KeyChord) -> Bool {
        if k.key == .tab { moveFocus(forward: !k.modifiers.contains(.shift)); return true }
        if k.key == .escape, !tree.overlays.isEmpty { closeOverlay(); return true }
        if let n = shortcut(k) { press(n); return true }
        guard tree.isAlive(focus) else { return false }
        let n = focus.index
        switch k.key {
        case .enter, .space:
            if tree.fields.has(n) || tree.actions[n]?.press == nil { return false }
            press(n)
        case .left, .right, .up, .down:
            guard tree.nodes[n].role == .slider, let set = tree.actions[n]?.set, let v = Float(tree.nodes[n].value) else { return false }
            let isMore = k.key == .up || k.key == (tree.boxes[n].isMirrored ? .left : .right)
            edit { set("\(v + (isMore ? 0.05 : -0.05))", &$0) }
        case .pageUp, .pageDown, .home, .end:
            var i = n
            while i >= 0, tree.boxes[i].style.scrolls.isEmpty { i = tree.boxes[i].parent }
            if i < 0 { return false }
            let now = tree.scroll(of: i), page = Double(tree.boxes[i].size.y) * 0.9
            let y = switch k.key { case .home: 0.0; case .end: Double.infinity; case .pageUp: now.y - page; default: now.y + page }
            tree.scroll(i, to: SIMD2(now.x, y), glides: true, at: time)
        default: return false
        }
        return true
    }

    /// The innermost element with these keys that can be seen.
    private func shortcut(_ k: KeyChord) -> Int32? {
        var best: (depth: Int, node: Int32)?
        for slot in tree.actions.allSlots where tree.actions[slot: slot]?.key == k {
            let n = tree.actions.element(at: slot), depth = tree.depth(of: n)
            if tree.isShown(n), !tree.nodes[n].state.contains(.disabled), depth > best?.depth ?? -1 { best = (depth, n) }
        }
        return best?.node
    }

    /// Does what an element does when it is pressed.
    mutating func press(_ n: Int32, by author: Author = .person) {
        guard !tree.nodes[n].state.contains(.disabled), let body = tree.actions[n]?.press else { return }
        let name = tree.nodes[n].label
        edit(by: author) { $0.name = name; body(&$0) }
    }
}
