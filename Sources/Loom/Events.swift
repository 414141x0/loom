// Loom/Events.swift
// Pointers, keys and what they lead to.

import FontLayout
import LoomFlow
import LoomFoundation
import LoomLayout

/// What a pointer or a finger does.
public enum PointerPhase: Sendable {
    case moved, down, up, left
    /// The other button, or a finger that stays.
    case menu
    /// What it was doing isn't meant any more, such as when it turns out that a finger scrolls.
    case cancelled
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
    /// Where and when it was pressed.
    var start = SIMD2<Float>(0, 0), since = -10.0
    /// Whether what is pressed follows it, and all that has been changed by that.
    var isDragging = false, stretch: Stretch?
    /// How it got to where it is.
    var track = Track()
    /// Whether it chooses texts.
    var isChoosing = false
    /// The row that a finger is on.
    var row: (list: NodeID, row: Int)?
    /// Whether it is a finger, which scrolls where a pointer chooses, and hides what it is on.
    var isFinger = false
    /// What was told last where it is.
    var over = NodeID.none
    /// Where it was before it moved, and what it will point at when it rests.
    var last = SIMD2<Float>(0, 0), next: (node: NodeID, time: Double)?
    /// When what is pressed has been held long enough.
    var held: Double?
    /// What a finger scrolls.
    var scrolled = NodeID.none
    /// When the last help was shown, so that the next one doesn't make anybody wait.
    var helped = -10.0
}

extension UI {
    // MARK: - Pointers

    /// Whether what is pressed follows the pointer, as a slider does.
    public var isDragging: Bool { pointer.isDragging }
    /// Whether what a pointer or finger does chooses texts.
    public var isChoosing: Bool { pointer.isChoosing }

    /// Takes in what a pointer or a finger does, in points from the top left corner.
    ///
    /// A finger that is pulled over a text scrolls it. When it stays, it chooses a word, and more if it is pulled then.
    /// - Parameter time: When it did so. Several events can come between two frames, and how fast a finger is depends on it.
    public mutating func pointer(_ phase: PointerPhase, x: Float, y: Float, clicks: Int = 1, modifiers: Modifiers = [], isFinger: Bool = false, time event: Double? = nil) {
        let p = SIMD2(x, y), event = event ?? time
        pointer.isFinger = isFinger
        if isNoting {
            if phase == .moved { mark(notable(at: p)) } else if phase == .down { pickForNote(at: p) }
            return
        }
        switch phase {
        case .moved:
            if pointer.isDragging, tree.isAlive(pointer.pressed) { pointer.track.add(p, at: event); return drag(.moved, p) }
            if pointer.isChoosing {
                let d = p - pointer.start
                pointer.last = p
                // A link that is pulled is part of what is chosen.
                if tree.isAlive(pointer.pressed) { if (d * d).sum() < 16 { return }; letGo(); pointer.isChoosing = true }
                return extendChoice(to: p)
            }
            let n = target(at: p)
            point(n, p)
            tellWay(p)
            if tree.isAlive(pointer.pressed) { setState(pointer.pressed.index, .pressed, n == pointer.pressed.index) }
        case .cancelled: cancelDrag()
        case .left: pointer.next = nil; pointer.row = nil; hover(-1); tellWay(nil)
        case .down:
            let n = target(at: p)
            pointer.start = p; pointer.since = time
            closeOverlay(ifOutside: p)
            pointer.last = p
            if n < 0, let r = choosableRow(at: p) {
                // What a finger touches may be scrolled. It is chosen when it lets go.
                if isFinger { pointer.row = (tree.id(r.list), r.row) } else { choose(nil); chooseRow(r.row, of: r.list, modifiers, clicks: clicks) }
                return focus(on: r.list)
            }
            // Texts are chosen where there is nothing to use. A link can become either.
            if n < 0 || tree.nodes[n].role == .link || tree.fields.has(n) {
                if n >= 0, tree.fields.has(n) { choose(nil) }
                else if !isFinger || clicks > 1 { beginChoice(at: p, clicks: clicks, isExtending: modifiers.contains(.shift)) }
            }
            guard n >= 0, !tree.nodes[n].state.contains(.disabled) else { return focus(on: -1) }
            pointer.pressed = tree.id(n)
            pointer.held = tree.actions[n]?.hold.map { time + $0 }
            hideHelp()
            if let touch = tree.actions[n]?.touch { edit { touch(true, &$0) } }
            setState(n, .pressed, true)
            focus(on: tree.nodes[n].flags.contains(.canFocus) ? n : -1)
            pointer.isDragging = tree.fields.has(n) || tree.actions[n]?.drag != nil
            if tree.fields.has(n) { point(at: p, in: n, clicks: clicks, isExtending: modifiers.contains(.shift)) }
            else if pointer.isDragging {
                pointer.track = Track(at: p, event)
                tree.take(n, at: time)
                drag(.began, p)
                // What it changes by being taken has to be told from what the finger does then.
                runParts()
                if tree.grip?.phase == .taken { tree.grip?.phase = .held }
            }
        case .up:
            if pointer.isChoosing {
                if choice?.isEmpty == true { choose(nil) } else if isFinger { showTextMenu() }
            } else if isFinger, choice != nil, target(at: p) < 0 { choose(nil) }
            if let r = pointer.row, tree.isAlive(r.list) { pointer.row = nil; chooseRow(r.row, of: r.list.index, clicks: clicks) }
            if pointer.isDragging, tree.isAlive(pointer.pressed) { pointer.track.add(p, at: event); drag(.ended, p) }
            // Who has to hold it and lets go has thought better of it.
            let isDone = pointer.isDragging || pointer.held != nil, n = letGo()
            if n >= 0, !isDone, tree.actions[n]?.hold == nil, target(at: p) == n { press(n) }
        case .menu:
            letGo()
            closeOverlay(ifOutside: p)
            pointer.start = p; pointer.last = p
            var n = tree.deepest(at: p)
            while n >= 0 {
                if let open = tree.actions[n]?[Actions.menu] { return edit(open) }
                if tree.fields.has(n), !tree.nodes[n].state.contains(.disabled) { return showFieldMenu(n, at: p) }
                n = tree.nodes[n].flags.contains(.isOverlay) ? -1 : tree.boxes[n].parent
            }
            // What was chosen stays if it is pressed. Otherwise it is the word there.
            if hasSelectedText, !isFinger { return showTextMenu() }
            if beginChoice(at: p, clicks: 2, isExtending: false), !isFinger { pointer.isChoosing = false; showTextMenu() }
        }
    }

    /// Forgets what is pressed. What is dragged goes back to where it was, and all that has changed on the way. Returns whether there was
    /// something.
    @discardableResult
    public mutating func cancelDrag() -> Bool {
        pointer.row = nil
        guard tree.isAlive(pointer.pressed) || pointer.isChoosing else { return false }
        if pointer.isDragging {
            drag(.cancelled, pointer.start)
            if let s = pointer.stretch { flow.commit(s.takenBack()) }
        }
        letGo()
        return true
    }

    /// Ends whatever the pointer does. Returns what was pressed, or -1.
    @discardableResult
    mutating func letGo() -> Int32 {
        let id = pointer.pressed
        tree.release(speed: .zero)
        pointer.pressed = .none; pointer.isDragging = false; pointer.stretch = nil; pointer.isChoosing = false; pointer.held = nil
        if !tree.isAlive(id) { return -1 }
        setState(id.index, .pressed, false)
        if let touch = tree.actions[id.index]?.touch { edit { touch(false, &$0) } }
        return id.index
    }

    private mutating func drag(_ phase: Drag.Phase, _ p: SIMD2<Float>) {
        let n = pointer.pressed.index
        if tree.fields.has(n) { if phase == .moved { point(at: p, in: n) }; return }
        guard let body = tree.actions[n]?.drag else { return }
        let f = tree.frame(of: n), d = p - pointer.start
        // From taking it to letting it go is one step.
        if phase == .began { pointer.stretch = Stretch() }
        var e = Edit(in: pointer.stretch, explains: flow.explains)
        let v = phase == .moved || phase == .ended ? pointer.track.speed : .zero
        if phase == .ended {
            // The last movements may not have been seen yet.
            runParts()
            tree.release(speed: v)
        }
        body(Drag(phase: phase, x: p.x - f.x, y: p.y - f.y, width: f.width, height: f.height, dx: d.x, dy: d.y, vx: v.x, vy: v.y), &e)
        take(e)
        if phase == .ended, let s = pointer.stretch { history.keep(s, name: tree.nodes[n].label) }
    }

    private mutating func hover(_ n: Int32) {
        let old = pointer.hovered
        if old == n { return }
        pointer.hovered = n
        if old >= 0, tree.boxes.isUsed(old) { setState(old, .hovered, false); if let h = tree.actions[old]?.hover { edit { h(false, &$0) } } }
        if n >= 0 { setState(n, .hovered, true); if let h = tree.actions[n]?.hover { edit { h(true, &$0) } } }
        showHelp(for: n)
    }
    /// Tells the innermost element that wants to know where the pointer is.
    private mutating func tellWay(_ p: SIMD2<Float>?) {
        if !tree.hasWays { return }
        var n = p.map { tree.deepest(at: $0) } ?? -1
        while n >= 0, tree.actions[n]?.way == nil { n = tree.boxes[n].parent }
        if tree.isAlive(pointer.over), pointer.over.index != n, let w = tree.actions[pointer.over.index]?.way { edit { w(nil, &$0) } }
        pointer.over = n < 0 ? .none : tree.id(n)
        if n >= 0, let p, let w = tree.actions[n]?.way { let f = tree.frame(of: n); edit { w(p - SIMD2(f.x, f.y), &$0) } }
    }
    /// Takes in where the pointer goes. On its way to an open submenu it may cross other items: as long as it is in the triangle between
    /// where it was and the near side of that menu, it means the menu.
    private mutating func point(_ n: Int32, _ p: SIMD2<Float>) {
        defer { pointer.last = p }
        guard n != pointer.hovered, let menu = tree.topOverlay, tree.nodes[menu].flags.contains(.isBeside), !tree.isIn(n, menu) else {
            pointer.next = nil
            return hover(n)
        }
        let f = tree.frame(of: menu), side = f.x > pointer.last.x ? f.x : f.x + f.width
        let a = pointer.last, b = SIMD2(side, f.y - 8), c = SIMD2(side, f.y + f.height + 8)
        func turn(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { let u = b - a, v = p - a; return u.x * v.y - u.y * v.x }
        let s = SIMD3(turn(a, b), turn(b, c), turn(c, a)), isInside = all(s .>= 0) || all(s .<= 0)
        if isInside, p != a { pointer.next = (n < 0 ? .none : tree.id(n), time + 0.25) } else { pointer.next = nil; hover(n) }
    }
    /// Whether something is waiting for a moment, so that there has to be an update when it comes.
    var isWaiting: Bool { pointer.held != nil || pointer.next != nil }
    /// When something is to be done, even if nobody does anything until then. Whoever has the window calls ``update(width:height:scale:time:)``
    /// at that time.
    public var nextMoment: Double? {
        var next = min(pointer.held ?? .infinity, pointer.next?.time ?? .infinity)
        next = min(next, spellingDue)
        for slot in tree.alarms.allSlots { next = min(next, tree.alarms[slot: slot]?.due ?? .infinity) }
        return next.isFinite ? next : nil
    }
    /// Does what is due.
    mutating func attend() {
        checkSpelling()
        for slot in tree.alarms.allSlots {
            guard let a = tree.alarms[slot: slot], time >= a.due else { continue }
            tree.alarms[slot: slot]?.due = .infinity
            edit(a.body)
        }
        if let t = pointer.held, time >= t {
            pointer.held = nil
            if tree.isAlive(pointer.pressed) { press(pointer.pressed.index) }
        }
        if let (id, t) = pointer.next, time >= t { pointer.next = nil; hover(tree.isAlive(id) ? id.index : -1) }
    }

    // MARK: - Help

    private mutating func showHelp(for n: Int32) {
        var i = n
        while i >= 0, tree.actions[i]?.help == nil { i = tree.nodes[i].flags.contains(.isOverlay) ? -1 : tree.boxes[i].parent }
        guard i >= 0, let text = tree.actions[i]?.help else { return hideHelp() }
        // Who has just read one gets the next at once.
        let isWarm = time - pointer.helped < 0.4 || help.value.map { time - $0.start > 0.6 } ?? false
        let help = help, at = tree.id(i), now = time
        edit { $0[help] = Help(text: text, at: at, start: now, isWarm: isWarm) }
    }
    private mutating func hideHelp() {
        guard let h = help.value else { return }
        if h.isWarm || time - h.start > 0.6 { pointer.helped = time }
        let help = help
        edit { $0[help] = nil }
    }
    struct Help: Equatable { var text: String, at: NodeID, start: Double, isWarm: Bool }
    /// What the interface adds by itself, over all that the program has.
    mutating func extras() {
        noteField()
        part(input: 1) { ui in
            let menu = ui.textMenu
            switch ui[menu] { case .open, .field: break; default: return }
            ui.popover("Text", .menu, at: .pointer, close: { $0[menu] = .closed }) { ui in
                ui.column(Style.width(.fill).minimum(width: 150).gap(1)) { $0.textMenuItems() }
            }
        }
        part(input: 0) { ui in
            guard let h = ui[ui.help], ui.tree.isAlive(h.at) else { return }
            ui.with(id: h.at) { ui in
                let n = ui.element(.none, #line, #column)
                var s = Style.padding(8, 4).radius(.control).glass(.floating).transition(.opacity.animation(.quick).delay(h.isWarm ? 0 : 0.6))
                s.box.isDetached = true
                ui.apply(s, to: n)
                ui.tree.anchors[n] = h.at
                ui.tree.nodes[n].flags.insert(.isGhost)
                ui.lift(n)
                ui.fill(n) { ui in ui.caption(h.text, .caption) }
            }
        }
    }
    private mutating func setState(_ n: Int32, _ s: NodeState, _ isOn: Bool) {
        if tree.nodes[n].state.isSuperset(of: s) == isOn { return }
        tree.nodes[n].state.set(s, isOn)
        let look = tree.nodes[n].look, isFocus = s.contains(.focused)
        if isFocus { tree.touch(n) }
        if tree.nodes[n].role == .link, tree.boxes[n].parent >= 0 { tree.repaint(tree.boxes[n].parent) }
        if isFocus || look.hoverFill != nil || look.pressFill != nil || look.glass != nil { tree.repaint(n) }
    }
    private mutating func closeOverlay(ifOutside p: SIMD2<Float>? = nil) {
        while let o = tree.topOverlay, let close = tree.actions[o]?[Actions.close] {
            if let p, tree.frame(of: o).contains(p.x, p.y) { return }
            // A submenu goes together with the menu it belongs to.
            let isMore = p != nil && tree.nodes[o].flags.contains(.isBeside)
            edit(close); runParts()
            if !isMore || tree.topOverlay == o { return }
        }
    }

    /// The element that takes what a pointer does at a place, or -1.
    func target(at p: SIMD2<Float>) -> Int32 {
        let n = pressable(at: p)
        if n >= 0 { return n }
        // Beside a bar at the edge of a screen, it is what is nearest in it.
        let all = tree.boxes[tree.root], pad = all.style.padding, left = all.isMirrored ? pad.end : pad.start, right = all.isMirrored ? pad.start : pad.end
        let q = pointwiseMax(pointwiseMin(p, all.size - SIMD2(right, pad.bottom) - 6), SIMD2(left, pad.top) + 6)
        if q == p { return -1 }
        let near = pressable(at: q)
        var k = near
        while k >= 0, !tree.nodes[k].look.bleeds { k = tree.nodes[k].flags.contains(.isOverlay) ? -1 : tree.boxes[k].parent }
        return k >= 0 ? near : -1
    }
    private func pressable(at p: SIMD2<Float>) -> Int32 {
        var n = tree.deepest(at: p)
        while n >= 0 {
            if tree.fields.has(n) { return n }
            // A row itself is chosen in another way than things in it are pressed.
            if tree.nodes[n].role == .row { return -1 }
            // Around a link that goes over several lines there is other text.
            if tree.nodes[n].role == .link, !isOnLink(n, p) { n = tree.boxes[n].parent; continue }
            if let a = tree.actions[n], a.press != nil || a.drag != nil || a.hover != nil || a.touch != nil { return n }
            if tree.nodes[n].flags.contains(.isOverlay) { return -1 }
            n = tree.boxes[n].parent
        }
        return -1
    }

    private func isOnLink(_ n: Int32, _ p: SIMD2<Float>) -> Bool {
        let parent = tree.boxes[n].parent
        guard parent >= 0, let t = tree.texts[parent] else { return true }
        var i = 0, c = tree.boxes[n].previous
        while c >= 0 { i &+= 1; c = tree.boxes[c].previous }
        let f = tree.frame(of: parent), pad = tree.boxes[parent].style.padding, links = t.spans.links
        let x = Double(p.x - f.x - (tree.boxes[parent].isMirrored ? pad.end : pad.start)), y = Double(p.y - f.y - pad.top)
        return links.indices.contains(i) && t.layout.selection(links[i].range).contains { x >= $0.x && x < $0.maxX && y >= $0.y && y < $0.maxY }
    }

    // MARK: - Scrolling

    /// Where a finger is with what it scrolls.
    public enum ScrollPhase: Sendable {
        /// A wheel, which has no fingers.
        case step
        /// It takes hold of what may still be moving, moves it, or lets go.
        case began, moved, ended
    }

    /// Scrolls what is under the pointer, or what is around that if it is at its end.
    ///
    /// Under a finger it can be pulled beyond its ends, less and less, and goes back when that lets go.
    /// - Parameters:
    ///   - dx: How far it has moved. When a finger lets go: how fast it was, in points a second.
    public mutating func scroll(x: Float, y: Float, dx: Float, dy: Float, _ phase: ScrollPhase = .step) {
        let p = SIMD2(x, y), d = SIMD2(Double(dx), Double(dy)), at = time
        hideHelp()
        var n = tree.deepest(at: p) { !$0.scrolls.isEmpty }
        func along(_ n: Int32) -> SIMD2<Double> {
            let axes = tree.boxes[n].style.scrolls
            return SIMD2(axes.contains(.horizontal) ? d.x : 0, axes.contains(.vertical) ? d.y : 0)
        }
        switch phase {
        case .step:
            while n >= 0 {
                let d = along(n)
                if d != .zero, tree.scroll(n, to: tree.scroll(of: n) - d, at: at) { return hover(target(at: p)) }
                n = tree.boxes[n].parent
            }
        case .began:
            pointer.scrolled = .none
            while n >= 0 {
                if let s = tree.spaces[n]?.place, s.scrolls, !s.glide.isNone || !s.y.isNone || !s.x.isNone { tree.catchScroll(n, at: at) }
                n = tree.boxes[n].parent
            }
        case .moved:
            if d == .zero { return }
            if !tree.isAlive(pointer.scrolled) {
                // The first one that can go there is meant for the whole movement.
                var i = n, first: Int32 = -1
                while i >= 0 {
                    let d = along(i), far = tree.longestScroll(of: i), to = tree.scroll(of: i) - d, can = tree.scrollable(i, to)
                    if d != .zero, far.max() > 0 {
                        if first < 0 { first = i }
                        if any((to .== can) .& (d .!= 0)) { first = i; break }
                    }
                    i = tree.boxes[i].parent
                }
                if first < 0 { return }
                pointer.scrolled = tree.id(first); pointer.row = nil
            }
            tree.pull(pointer.scrolled.index, by: along(pointer.scrolled.index), at: at)
            hover(target(at: p))
        case .ended:
            let id = pointer.scrolled
            pointer.scrolled = .none
            guard tree.isAlive(id) else { return }
            if let i = tree.fling(id.index, speed: along(id.index), at: at), let stopped = tree.actions[id.index]?.stop { edit { stopped(i, &$0) } }
        }
    }

    /// Scrolls until an element is in sight.
    mutating func reveal(_ n: Int32) {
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
            tree.fields[focus.index]?.text.due = .infinity
            setState(focus.index, .focused, false); setState(focus.index, .ringed, false)
        }
        focus = n < 0 ? .none : tree.id(n)
        if n >= 0 { setState(n, isRinged ? ring : .focused, true); reveal(n); tree.fields[n]?.text.due = time }
    }
    /// The element that gets keys.
    public var focused: NodeID? { tree.isAlive(focus) ? focus : nil }

    /// Goes to the next element that takes keys, in the order in which they are read.
    public mutating func moveFocus(forward: Bool) {
        var all: [Int32] = [], pending = [tree.topOverlay ?? tree.root]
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
        if k.key == .escape, cancelDrag() { return true }
        if k.key == .escape, isNoting { isPickingForNote = false; return true }
        if k.key == .escape, tree.topOverlay != nil { closeOverlay(); return true }
        if k.key == .escape, choice != nil { choose(nil); return true }
        if let n = shortcut(k) { press(n); return true }
        guard tree.isAlive(focus) else { return false }
        let n = focus.index
        if keyInList(k, n) { return true }
        switch k.key {
        case .enter, .space:
            if k.key == .enter, let submit = tree.actions[n]?.submit { edit(submit); return true }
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
        case .delete:
            guard let f = tree.fields[n], f.text.string.isEmpty, let back = tree.actions[n]?.back else { return false }
            edit(back)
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

extension Tree {
    /// Whether an element is in another one, or is that one.
    func isIn(_ n: Int32, _ outer: Int32) -> Bool {
        var i = n
        while i >= 0 { if i == outer { return true }; i = boxes[i].parent }
        return false
    }
    /// Stops what still moves where it is seen now.
    fileprivate mutating func catchScroll(_ n: Int32, at time: Double) {
        guard let now = spaces[n]?.place.scroll(at: time) else { return }
        let to = scrollable(n, now)
        animate(n) { p in
            p.scroll = to
            p.glide = .none; p.x = .none; p.y = .none; p.pose.x = 0; p.pose.y = 0; p.scrolled = time
        }
        spaces[n]?.excess = .zero
        share(n)
    }
    fileprivate mutating func pull(_ n: Int32, by d: SIMD2<Double>, at time: Double) {
        guard let s = spaces[n] else { return }
        let far = longestScroll(of: n), wanted = s.place.scroll + s.excess - d, to = scrollable(n, wanted)
        let excess = wanted - to, size = pointwiseMax(SIMD2<Double>(boxes[n].size), SIMD2(repeating: 1))
        // However far the finger goes, it never comes farther than the size of what is seen.
        func soft(_ v: Double, _ size: Double) -> Float { let a = v.magnitude; return Float((v < 0 ? -1 : 1) * (1 - 1 / (a * 0.55 / size + 1)) * size) }
        spaces[n]?.excess = excess
        animate(n) { p in
            p.scroll = to; p.glide = .none; p.x = .none; p.y = .none; p.scrolled = time
            p.pose.x = far.x > 0 ? soft(excess.x, size.x) : 0; p.pose.y = far.y > 0 ? soft(excess.y, size.y) : 0
        }
        share(n)
    }
    /// Lets it go on by itself, slower and slower. Returns the child it will stop at, if it stops at children.
    fileprivate mutating func fling(_ n: Int32, speed v: SIMD2<Double>, at time: Double) -> Int? {
        guard let s = spaces[n] else { return nil }
        if s.excess != .zero {
            spaces[n]?.excess = .zero
            animate(n) { p in
                p.take(Pose(), .spring(duration: 0.5), at: time)
                p.scrolled = time
            }
            share(n)
            return boxes[n].style.snaps ? stop(n, near: s.place.scroll).child : nil
        }
        // A spring without swing that starts at the right speed is nothing but friction. One that is stopped by the end goes a little beyond.
        let friction = Drag.friction, from = s.place.scroll, wanted = from - v * friction, snaps = boxes[n].style.snaps
        let to = snaps ? stop(n, near: wanted) : (at: scrollable(n, wanted), child: 0)
        guard snaps || max(v.x.magnitude, v.y.magnitude) > 20, scroll(n, to: to.at, at: time) else { return snaps ? to.child : nil }
        func motion(_ i: Int) -> Motion {
            let way = from[i] - to.at[i], isShort = snaps || way.magnitude < v[i].magnitude * friction * 0.98
            return way == 0 ? .none : Motion(.spring(duration: snaps ? 0.45 : isShort ? 0.6 : 2 * .pi * friction), from: Float(way), speed: Float(-v[i]), at: time)
        }
        spaces[n]?.place.x = motion(0); spaces[n]?.place.glide = motion(1)
        share(n)
        return snaps ? to.child : nil
    }
    /// Scrolls to a child of an element that stops at children.
    mutating func go(_ n: Int32, to child: Int, glides: Bool, at time: Double) {
        let all = stops(n)
        if all.indices.contains(child) { scroll(n, to: all[child], glides: glides, at: time) }
    }
}
