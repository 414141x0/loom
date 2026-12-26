// Loom/Transition.swift
// How elements come and go, and how they say something.

import LoomFlow
import LoomFoundation
import LoomLayout

/// How an element comes and how it goes.
///
///     ui.column(.padding(12).glass().transition(.scale(0.9).combined(with: .opacity))) { … }
///
/// An element that comes together with what it is in doesn't have to say so, unless it is ``always()``. One that goes stays until it is out
/// of sight, and can be called back on the way.
public struct Transition: Equatable, BitwiseCopyable, Sendable {
    /// How it is when it isn't there. `x` and `y` count in its own size, `dx` and `dy` in points.
    struct Away: Equatable, BitwiseCopyable, Sendable {
        var x: Float = 0, y: Float = 0, dx: Float = 0, dy: Float = 0, scale: Float = 1, turn: Float = 0, fades = false, zooms = false
        func pose(_ size: SIMD2<Float>, from here: Pose, isMirrored: Bool) -> Pose {
            let side: Float = isMirrored ? -1 : 1
            return Pose(
                x: here.x + (x * size.x + dx) * side, y: here.y + y * size.y + dy, scale: here.scale * scale, turn: here.turn + turn,
                opacity: fades ? 0 : here.opacity, zoom: zooms ? 1 : 0)
        }
    }
    var enter = Away(), leave = Away(), entering = Animation.smooth, leaving = Animation.snappy, isAlways = false
    private init(_ a: Away) { enter = a; leave = a }

    /// There at once, and gone at once.
    public static let identity = Transition(Away())
    /// For menus. Whoever opens one wants what is in it, and doesn't wait for it. When it goes, it does so softly.
    public static let menu = asymmetric(identity, opacity.animation(.spring(duration: 0.22)))
    public static let opacity = Transition(Away(fades: true))
    /// Grows from a part of its size.
    public static func scale(_ s: Float = 0.9) -> Transition { Transition(Away(scale: s)) }
    /// Comes from somewhere next to where it belongs, in points.
    public static func offset(x: Float = 0, y: Float = 0) -> Transition { Transition(Away(dx: x, dy: y)) }
    public enum Edge: Sendable { case top, bottom, leading, trailing }
    /// Comes in over an edge of its own box, as a sheet does.
    public static func move(_ edge: Edge) -> Transition {
        switch edge {
        case .top: Transition(Away(y: -1))
        case .bottom: Transition(Away(y: 1))
        case .leading: Transition(Away(x: -1))
        case .trailing: Transition(Away(x: 1))
        }
    }
    /// Comes out of the element that has the same ``Style/matched(_:)``, and goes back into it.
    public static let zoom: Transition = {
        var t = Transition(Away(zooms: true))
        t.entering = .spring(duration: 0.45); t.leaving = .spring(duration: 0.38)
        return t
    }()

    /// Both at once.
    public func combined(with o: Transition) -> Transition {
        func both(_ a: Away, _ b: Away) -> Away {
            Away(x: a.x + b.x, y: a.y + b.y, dx: a.dx + b.dx, dy: a.dy + b.dy, scale: a.scale * b.scale, turn: a.turn + b.turn, fades: a.fades || b.fades, zooms: a.zooms || b.zooms)
        }
        var t = self
        t.enter = both(enter, o.enter); t.leave = both(leave, o.leave); t.isAlways = isAlways || o.isAlways
        return t
    }
    /// Comes in one way and goes in another.
    public static func asymmetric(_ enter: Transition, _ leave: Transition) -> Transition {
        var t = enter
        t.leave = leave.leave; t.leaving = leave.leaving
        return t
    }
    public func animation(_ a: Animation) -> Transition { var t = self; t.entering = a; t.leaving = a; return t }
    /// Waits before it comes, not before it goes.
    public func delay(_ seconds: Double) -> Transition { var t = self; t.entering = t.entering.delay(seconds); return t }
    /// Also when everything around it is new.
    public func always() -> Transition { var t = self; t.isAlways = true; return t }
}

/// Something short that an element does when a value changes, so that a person looks there.
public enum Reaction: UInt8, Hashable, BitwiseCopyable, Sendable {
    /// Something has arrived.
    case bounce
    /// It gives way for a moment: this was heard.
    case pulse
    /// No.
    case shake
}
/// The same for symbols.
public enum SymbolReaction: UInt8, Hashable, BitwiseCopyable, Sendable { case bounce, wiggle, redraw }

/// What only some elements do.
struct Manner: Equatable, BitwiseCopyable {
    var transition: Transition?
    /// Elements that are the same thing in two places have the same.
    var match: Identity?
    var cue: Identity?, reaction = Reaction.bounce
    var isEmpty: Bool { transition == nil && match == nil && cue == nil }
}

extension Style {
    /// How it comes and goes.
    public func transition(_ t: Transition) -> Style { with { $0.manner.transition = t } }
    /// Says that it is the same thing as another element: a card, and the page that it opens. See ``Transition/zoom``.
    public func matched(_ id: some Hashable) -> Style { with { $0.manner.match = Identity(id) } }
    /// Does something short whenever a value is another one than before.
    public func reaction(_ r: Reaction, on value: some Hashable) -> Style { with { $0.manner.reaction = r; $0.manner.cue = Identity(value) } }
    /// Seen larger or smaller, without needing another place for it.
    public func scale(_ v: Float) -> Style { with { $0.scale = v } }
    /// Seen somewhere else than it is, for what follows a finger.
    public func offset(_ x: Float, _ y: Float) -> Style { with { $0.offset = SIMD2(x, y) } }
    /// Seen turned, clockwise, in turns.
    public func turned(_ v: Float) -> Style { with { $0.turn = v } }
    /// Around which point it grows and turns, as a part of its size.
    public func anchored(_ x: Float, _ y: Float) -> Style { with { $0.pivot = SIMD2(x, y) } }
}

// MARK: - Coming and going

extension Tree {
    /// The next child that isn't on its way out.
    @inline(__always) func present(_ n: Int32) -> Int32 {
        var n = n
        while n >= 0, nodes[n].flags.contains(.isLeaving) { n = boxes[n].next }
        return n
    }
    /// The one on top of all others.
    var topOverlay: Int32? { overlays.last { nodes[$0].flags.isDisjoint(with: [.isLeaving, .isGhost]) } }

    /// Lets all that is in an element go another way than it wanted to.
    mutating func redirect(_ n: Int32, to t: Transition) {
        var c = boxes[n].first
        while c >= 0 {
            if let old = manners[c]?.transition { manners[c]?.transition = .asymmetric(old, t) }
            c = boxes[c].next
        }
    }
    /// Whether an element is seen going when it is removed.
    func leaves(_ n: Int32) -> Bool { manners[n]?.transition != nil && !isQuiet && spaces.has(n) && !nodes[n].flags.contains(.isNew) && isShown(n) }
}

extension UI {
    /// Lets an element go. Until it is out of sight, it is only a picture.
    mutating func leave(_ n: Int32) {
        guard let t = tree.manners[n]?.transition, let s = tree.spaces[n]?.place else { return }
        var box = tree.boxes[n].style
        box.isDetached = true
        tree.boxes.setStyle(n, box, mirrored: tree.boxes[n].isMirrored)
        tree.nodes[n].flags.insert(.isLeaving)
        tree.leaving.append(n)
        var pending = [n]
        while let i = pending.popLast() {
            if let p = tree.parts[i] { flow.remove(p.observer); tree.parts[i] = nil }
            tree.actions[i] = nil; tree.nodes[i].flags.remove(.canFocus)
            var c = tree.boxes[i].first
            while c >= 0 { pending.append(c); c = tree.boxes[c].next }
        }
        display.findSource(n, &tree)
        let time = display.view.time, isCalm = display.isCalm, pose = t.leave.pose(tree.boxes[n].size, from: s.pose, isMirrored: tree.boxes[n].isMirrored)
        tree.animate(n) { $0.take(isCalm ? Pose(opacity: 0) : pose, t.leaving, isCalm: isCalm, at: time) }
        tree.touch(tree.boxes[n].parent)
    }
    /// Calls an element back that was on its way out.
    mutating func recall(_ key: Identity) -> Int32? {
        guard !tree.leaving.isEmpty, let i = tree.leaving.firstIndex(where: { tree.nodes[$0].key == key && tree.boxes[$0].parent == cursor.parent }) else { return nil }
        let n = tree.leaving.remove(at: i)
        tree.nodes[n].flags.remove(.isLeaving)
        tree.touch(n); tree.repaintAll(in: n)
        return n
    }
    /// Removes those that can't be seen any more.
    mutating func sweep() {
        let time = display.view.time
        for n in tree.leaving where !(tree.spaces[n]?.place.isMoving(time) ?? false) { discard(n) }
    }
}

extension DisplayList {
    /// Looks for the box that an element comes out of or goes back into.
    func findSource(_ n: Int32, _ tree: inout Tree) {
        guard let m = tree.manners[n], let id = m.match, let t = m.transition, t.enter.zooms || t.leave.zooms else { return }
        for slot in tree.manners.allSlots {
            let o = tree.manners.element(at: slot)
            guard o >= 0, o != n, tree.manners[slot: slot]?.match == id, tree.isShown(o), !tree.nodes[o].flags.contains(.isLeaving) else { continue }
            let a = tree.frame(of: o), b = tree.frame(of: n), radius = tree.nodes[o].look.radius
            tree.animate(n) { $0.source = SIMD4(a.x - b.x, a.y - b.y, a.x - b.x + a.width, a.y - b.y + a.height).asBox; $0.sourceRadius = radius }
            return
        }
        // Nobody is there. It comes out of its own middle.
        let s = tree.boxes[n].size
        tree.animate(n) { $0.source = SIMD4(s.x * 0.1, s.y * 0.1, s.x * 0.8, s.y * 0.8) }
    }

    /// Lets elements come that are there for the first time.
    mutating func greet(_ tree: inout Tree) {
        for n in tree.arrived where tree.boxes.isUsed(n) {
            guard let t = tree.manners[n]?.transition, let there = tree.spaces[n]?.place.pose else { continue }
            let p = tree.boxes[n].parent
            if !t.isAlways, p < 0 || tree.nodes[p].flags.contains(.isNew) { continue }
            findSource(n, &tree)
            let time = view.time, isCalm = isCalm, size = tree.boxes[n].size, isMirrored = tree.boxes[n].isMirrored
            tree.animate(n) { p in
                let from = t.enter.pose(size, from: there, isMirrored: isMirrored)
                p.pose = isCalm ? Pose(x: there.x, y: there.y, scale: there.scale, turn: there.turn, opacity: 0) : from
                p.take(there, t.entering, at: time)
            }
        }
        tree.arrived.removeAll(keepingCapacity: true)
    }
}
extension SIMD4<Float> { fileprivate var asBox: SIMD4<Float> { SIMD4(x, y, z - x, w - y) } }
