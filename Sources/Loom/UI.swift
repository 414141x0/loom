// Loom/UI.swift
// An interface: its elements, and how they are made and made again.

package import LocaleKit
public import FontLayout
public import LoomFlow
package import LoomFoundation
public import LoomLayout
public import LoomLight

/// An interface.
///
/// Its body describes what there is. It runs again when something it has read is another value, and what it says then is
/// compared with what is there while it runs:
///
///     let count = Cell(0)
///     var ui = UI(fonts: fonts) { ui in
///         ui.text("\(ui[count])", .title)
///         ui.button("Add") { edit in edit[count] += 1 }
///     }
///     ui.update(width: 800, height: 600, scale: 2, time: now)
///
/// What it is made of has three parts, each of which knows only those before it:
///
/// - `flow`: which values depend on which.
/// - `tree`: the elements, their layout, and what is attached to them.
/// - `display`: what of it can be seen, as a list for the GPU.
///
/// Everything here is on one thread. Others read an ``Outline`` and send a ``Command``.
public struct UI: ~Copyable {
    public internal(set) var flow = Flow()
    public internal(set) var history = History()
    var tree = Tree()
    /// What renderers read.
    public var display = DisplayList()
    /// Observers that `runParts` goes through.
    private var waiting: [Int32] = []

    var setter: TextSetter
    /// Texts in other languages.
    public var catalog = Catalog()
    /// What whoever has the window does for it.
    public let services = Services()
    /// Where rows are made that aren't in sight.
    var spare: Aside?
    package let currentLocale = Cell(Locale())
    let currentDay = Cell<Day?>(nil), currentNarrow = Cell(false), currentKeyboard = Cell(false), help = Cell<Help?>(nil)
    package let currentDaylight = Cell(Daylight(sun: Sun(altitude: 30, azimuth: 200)))

    /// Where the next element goes, and what it gets from those it is in.
    var cursor = Cursor(), surroundings = Surroundings()

    /// What others need at the edges, and how much a keyboard covers.
    private var insets = Edges()
    var covered: Float = 0
    /// Whether where one writes may be out of sight since the last layout.
    var isFocusHidden = false

    // Pointers and keys.
    var pointer = Pointer()
    var focus = NodeID.none
    /// Texts that were chosen.
    var choice: TextChoice?
    let textMenu = Cell(TextMenu.closed)
    /// Is given all that is kept from now on, and where, so that it can be what it was when the program ran before.
    package var recall: ((Identity, AnyObject) -> Void)?
    /// The field that a menu is about.
    var menuField = NodeID.none
    /// What a note is being written about, and what was written. See ``beginNote()``.
    let noteAbout = Cell<NodeID?>(nil), noteSaid = Cell<String?>(nil)
    var isNoting = false, marked = NodeID.none

    var outlined: Outline?
    /// Why parts were made again, while somebody wants to know.
    var log = RemakeLog()
    /// What the last update did.
    public internal(set) var work = Work()

    /// How much an update had to do.
    public struct Work: Equatable, Sendable {
        /// Parts that ran, elements they called, elements that were made or removed.
        public var parts = 0, elements = 0, made = 0, removed = 0
        /// Boxes that were looked at, texts that were measured, instances that were made or copied.
        public var boxes = 0, texts = 0, painted = 0, copied = 0
    }

    /// - Parameters:
    ///   - fonts: Finds fonts for texts. It is asked once for each kind.
    ///   - body: Everything there is.
    public init(fonts: @escaping (Typeface) -> FontCascade, _ body: @escaping (inout UI) -> Void) {
        setter = TextSetter(fonts: fonts)
        let all: (inout UI) -> Void = { body(&$0); $0.extras() }
        tree.parts[tree.root] = Part(observer: flow.addObserver(for: tree.root), body: all, input: nil, surroundings: Surroundings())
        run(tree.root)
    }
    // It has to be here. Without it, each module that has an interface takes it apart by itself, and the linker looks in vain for types that
    // only this module knows (Swift 6.4.2).
    deinit {}

    // MARK: - Values

    /// The value of a cell. The part that runs now depends on it.
    public subscript<Value>(_ cell: Cell<Value>) -> Value { mutating get { flow[cell] } }
    /// The value of a rule. The part that runs now depends on it.
    public subscript<Value>(_ rule: Rule<Value>) -> Value { mutating get { flow[rule] } }

    /// A value that lives as long as the element that is being made: what is open, what was typed so far.
    public mutating func state<Value>(_ initial: @autoclosure () -> Value, file: String = #fileID, line: UInt32 = #line, column: UInt32 = #column) -> Cell<Value> {
        kept(line: line, column: column) { Cell(initial(), file: file, line: line) }
    }
    public mutating func state<Value: Equatable>(_ initial: @autoclosure () -> Value, file: String = #fileID, line: UInt32 = #line, column: UInt32 = #column) -> Cell<Value> {
        kept(line: line, column: column) { Cell(initial(), file: file, line: line) }
    }
    /// An object that lives as long as the element that is being made.
    package mutating func kept<Object: AnyObject>(line: UInt32 = #line, column: UInt32 = #column, _ make: () -> Object) -> Object {
        let n = cursor.parent, key = cursor.prefix.adding(line: line, column: column)
        if let known = tree.kept[n] { for k in known where k.key == key { if let o = k.object as? Object { return o } } }
        let new = make()
        if !tree.kept.has(n) { tree.kept[n] = [] }
        tree.kept[n]?.append(Kept(key: key, object: new))
        if let recall { recall(tree.path(n).adding(key.rawValue), new) }
        return new
    }

    /// Changes something from outside, such as when an answer has come from a server.
    public mutating func edit(by author: Author = .person, _ body: (inout Edit) -> Void) {
        var e = Edit(by: author, explains: flow.explains)
        body(&e)
        take(e)
        history.keep(e)
    }
    /// Lets everybody know what an edit has changed.
    mutating func take(_ e: borrowing Edit) {
        if !e.isEmpty, flow.explains { log.name = e.name; log.author = e.author }
        flow.commit(e)
    }
    /// Takes the last step back. With `author`, only if it was theirs. Returns whether there was one.
    @discardableResult
    public mutating func undo(by author: Author? = nil) -> Bool {
        if let e = history.undo(by: author) { flow.commit(e); return true }
        return false
    }
    /// Does the last step that was taken back again.
    @discardableResult
    public mutating func redo(by author: Author? = nil) -> Bool {
        if let e = history.redo(by: author) { flow.commit(e); return true }
        return false
    }

    /// Says what time it is, before somebody does something: what moves because of that begins now.
    public mutating func advance(to time: Double) { display.view.time = max(display.view.time, time) }

    // MARK: - What is around everything

    /// The colours at the place where the next element goes.
    public var theme: Theme { surroundings.theme }
    /// Whether reading goes from right to left here.
    public var isMirrored: Bool { surroundings.isMirrored }
    /// Whether there is room for only one thing at a time, on a phone or in a small window.
    /// This, not the platform, is what a layout should go by.
    public var isNarrow: Bool { mutating get { flow[currentNarrow] } }

    /// The light everything is seen in.
    public var lighting: Lighting { display.glazier.lighting }
    /// Lets the light change. Glass follows without any element being made again. Only the ink changes with day and night.
    /// - Parameter wipes: Whether one light gives way to the other little by little, beginning where somebody has just pressed something.
    public mutating func setLighting(_ l: Lighting, wipes: Bool = false) {
        let old = lighting, time = display.view.time
        if old == l { return }
        if wipes, l.isDark != old.isDark {
            let isAsked = time - pointer.since < 0.6 && !display.isCalm
            display.wipe(from: isAsked ? pointer.start : nil, at: time)
        }
        display.glazier.lighting = l
        if l.isDark != old.isDark || l.canvas != old.canvas { setTheme { $0.isLight = l.isDark; $0.canvas = Color(linear: l.canvas) } }
    }
    /// The sky over this place, now. It is kept up to date by who has the window.
    public var daylight: Daylight { mutating get { flow[currentDaylight] } }
    public mutating func setDaylight(_ d: Daylight) { let c = currentDaylight; if c.value != d { edit { $0[c] = d } } }
    /// What the person needs, as they have told the system.
    /// - Parameters:
    ///   - lessMotion: Things fade instead of moving.
    ///   - moreContrast: Lines and faint texts are stronger, and glass hides more of what is behind it.
    public mutating func setNeeds(lessMotion: Bool, moreContrast: Bool) {
        display.isCalm = lessMotion
        if theme.isStrong != moreContrast { setTheme { $0.isStrong = moreContrast } }
    }
    /// Whether the person wants things to fade instead of moving.
    public var prefersLessMotion: Bool { display.isCalm }
    /// The colours of what is most important and of what can't be taken back. This can be said in the body of a program.
    public mutating func setAccent(_ accent: Color, danger: Color? = nil) {
        setTheme { $0.accent = accent; if let danger { $0.danger = danger } }
    }
    private mutating func setTheme(_ change: (inout Theme) -> Void) {
        guard var part = tree.parts[tree.root] else { return }
        let old = part.surroundings.theme
        change(&part.surroundings.theme)
        // A body may say its accent each time it runs. Only another one makes it run again.
        if part.surroundings.theme == old { return }
        tree.parts[tree.root] = part
        flow.stale(part.observer)
        tree.repaintAll()
    }

    /// Room at the edges that belongs to somebody else, such as a camera or the buttons of a window. What is painted goes on behind them.
    public mutating func setInsets(_ e: Edges) { insets = e; makeRoom() }
    /// How much of the lower edge a keyboard on the screen covers. Pages end above it, sheets rise with it, and where one writes stays in sight.
    public mutating func setKeyboard(height: Float) {
        if covered == height { return }
        covered = height
        let isThere = height > 0, cell = currentKeyboard
        if cell.value != isThere { edit { $0[cell] = isThere } }
        for o in tree.overlays { tree.boxes.mark(o) }
        makeRoom()
        isFocusHidden = true
    }
    /// Whether a keyboard on the screen covers a part of it.
    public var hasKeyboard: Bool { mutating get { flow[currentKeyboard] } }
    private mutating func makeRoom() {
        var e = insets
        e.bottom = max(e.bottom, covered)
        var s = tree.boxes[tree.root].style
        if s.padding == e { return }
        s.padding = e
        tree.boxes.setStyle(tree.root, s, mirrored: tree.boxes[tree.root].isMirrored)
        tree.needsPaint = true
    }

    // MARK: - Making elements

    /// Where the next element goes.
    struct Cursor {
        var parent: Int32 = -1
        /// The child that comes next if everything is as before.
        var next: Int32 = -1
        /// What tells the elements of a loop from those of another.
        var prefix = Identity.root
        /// Children that weren't called yet, once some have come in another order.
        var remaining: [Identity: Int32]?
    }

    /// Tells elements in a loop apart, so that they stay the same when the order changes.
    ///
    ///     for file in files { ui.with(id: file.id) { ui in … } }
    public mutating func with(id: some Hashable, _ body: (inout UI) -> Void) { with(Identity(id), body) }
    package mutating func with(_ id: Identity, _ body: (inout UI) -> Void) {
        let outer = cursor.prefix
        cursor.prefix = outer.adding(id.rawValue)
        body(&self)
        cursor.prefix = outer
    }

    /// The element for a call: the one that was there, or a new one.
    mutating func element(_ role: Role, _ line: UInt32, _ column: UInt32) -> Int32 {
        let key = cursor.prefix.adding(line: line, column: column), next = cursor.next
        work.elements &+= 1
        if let n = recall(key) {
            if n != next { tree.boxes.detach(n); tree.boxes.insert(n, into: cursor.parent, before: next) }
            tree.markPath(cursor.parent)
            return n
        }
        if next >= 0 {
            if tree.nodes[next].key == key { cursor.next = tree.present(tree.boxes[next].next); return next }
            if let n = find(key) {
                tree.boxes.detach(n)
                tree.boxes.insert(n, into: cursor.parent, before: next)
                tree.markPath(cursor.parent); tree.touch(cursor.parent)
                return n
            }
        }
        work.made &+= 1
        return tree.make(role, key, in: cursor.parent, before: next, mirrored: surroundings.isMirrored)
    }

    /// Looks for an element among those that weren't called yet.
    private mutating func find(_ key: Identity) -> Int32? {
        if cursor.remaining != nil {
            guard let i = cursor.remaining?.removeValue(forKey: key), tree.boxes.isUsed(i), tree.boxes[i].parent == cursor.parent else { return nil }
            return i
        }
        // Mostly it is close by.
        var i = cursor.next, n = 0
        while i >= 0, n < 8 { if tree.nodes[i].key == key { return i }; i = tree.present(tree.boxes[i].next); n &+= 1 }
        if i < 0 { return nil }
        var all: [Identity: Int32] = [:]
        while i >= 0 { if all[tree.nodes[i].key] == nil { all[tree.nodes[i].key] = i }; i = tree.present(tree.boxes[i].next) }
        let found = all.removeValue(forKey: key)
        cursor.remaining = all
        return found
    }

    /// Makes what is in an element. What was there and isn't called is removed.
    mutating func fill(_ n: Int32, _ body: (inout UI) -> Void) {
        let outer = cursor, theme = surroundings.theme, isOver = surroundings.isOver
        surroundings.isOver = tree.nodes[n].look.glass == nil && isOverOthers(n)
        // Texts on glass are written in the ink that can be read on it.
        if let g = tree.nodes[n].look.glass { surroundings.theme.isLight = display.glazier.hasLightInk(g) }
        cursor = Cursor(parent: n, next: tree.present(tree.boxes[n].first))
        body(&self)
        while cursor.next >= 0 { let gone = cursor.next; cursor.next = tree.present(tree.boxes[gone].next); remove(gone) }
        cursor = outer
        surroundings.theme = theme; surroundings.isOver = isOver
        adopt(n)
    }

    /// Lets those around something take all the room, or no longer, as it does.
    private mutating func adopt(_ n: Int32) {
        var n = n
        // The one that is being made looks at all that is in it when it is done.
        while n >= 0, n != cursor.parent, tree.nodes[n].flags.contains(.hugs) {
            var s = tree.boxes[n].style, wide = false, high = false, limit = SIMD2<Float>(.infinity, .infinity), count = 0, c = tree.boxes[n].first
            while c >= 0 {
                let k = tree.boxes[c].style
                if !k.isDetached, !k.isExtra { wide = wide || k.width.isFill; high = high || k.height.isFill; limit = k.maximum; count &+= 1 }
                c = tree.boxes[c].next
            }
            let old = tree.boxes[n].style
            // Only what nobody has said is taken over.
            func take(_ l: inout Length, _ flag: Node.Flags, _ fills: Bool) {
                if fills, l == .fit { l = .fill; tree.nodes[n].flags.insert(flag) }
                else if !fills, tree.nodes[n].flags.contains(flag) { l = .fit; tree.nodes[n].flags.remove(flag) }
            }
            take(&s.width, .fillsWidth, wide); take(&s.height, .fillsHeight, high)
            // What takes all the room only because of the one thing in it takes no more than that does.
            if tree.nodes[n].flags.contains(.takesLimit) || s.maximum == SIMD2(.infinity, .infinity) {
                let takes = tree.nodes[n].flags
                s.maximum = SIMD2(
                    count == 1 && takes.contains(.fillsWidth) ? limit.x + s.padding.start + s.padding.end : .infinity,
                    count == 1 && takes.contains(.fillsHeight) ? limit.y + s.padding.top + s.padding.bottom : .infinity)
                tree.nodes[n].flags.set(.takesLimit, s.maximum != SIMD2(.infinity, .infinity))
            }
            if s == old { return }
            tree.boxes.setStyle(n, s, mirrored: tree.boxes[n].isMirrored)
            n = tree.boxes[n].parent
        }
    }

    mutating func remove(_ n: Int32) { if tree.leaves(n) { leave(n) } else { discard(n) } }
    mutating func discard(_ n: Int32) {
        tree.markPath(tree.boxes[n].parent); tree.touch(tree.boxes[n].parent)
        tree.boxes.detach(n)
        var pending = [n]
        while let i = pending.popLast() {
            var c = tree.boxes[i].first
            while c >= 0 { pending.append(c); c = tree.boxes[c].next }
            if let p = tree.parts[i] { flow.remove(p.observer) }
            display.forget(i)
            tree.release(i)
            work.removed &+= 1
        }
    }

    // MARK: - Saying what an element is

    mutating func apply(_ style: Style, to n: Int32) {
        var box = style.box
        if style.hugs {
            if box.width == .fit, tree.nodes[n].flags.contains(.fillsWidth) { box.width = .fill }
            if box.height == .fit, tree.nodes[n].flags.contains(.fillsHeight) { box.height = .fill }
            if tree.nodes[n].flags.contains(.takesLimit) {
                if box.maximum == SIMD2(.infinity, .infinity) { box.maximum = tree.boxes[n].style.maximum } else { tree.nodes[n].flags.remove(.takesLimit) }
            }
        }
        tree.boxes.setStyle(n, box, mirrored: surroundings.isMirrored)
        tree.nodes[n].flags.set(.hugs, style.hugs); tree.nodes[n].flags.set(.isWrapper, style.isWrapper)
        tree.nodes[n].flags.set(.hasLightInk, surroundings.theme.isLight)
        if style.isRaised != tree.nodes[n].flags.contains(.isRaised) {
            tree.nodes[n].flags.set(.isRaised, style.isRaised); tree.hasRaised = true
            tree.markPath(tree.boxes[n].parent)
        }
        if style.isSelectable != tree.scopes.has(n) { tree.scopes[n] = style.isSelectable ? () : nil }
        tree.nodes[n].motion = style.motion
        setManner(n, style.manner)
        setLook(n, style.look)
        // Glass that is laid over others floats, unless hardly anything can be seen through it.
        let floats = (style.look.glass?.frost ?? 9) < 1.5 && box.scrolls == [] && (tree.nodes[n].role == .popover || box.isDetached || isOverOthers(n))
        if floats != tree.nodes[n].flags.contains(.floats) {
            tree.nodes[n].flags.set(.floats, floats)
            if floats { tree.floats.append(n) } else { tree.floats.removeAll { $0 == n } }
            tree.repaintAll(in: n)
        }
        setSpace(n, style, floats: floats)
        if style.rail != 0 || tree.rails.has(n), tree.rails[n] ?? 0 != style.rail {
            tree.rails[n] = style.rail == 0 ? nil : style.rail
            tree.join(n)
        }
    }

    private mutating func setManner(_ n: Int32, _ m: Manner) {
        guard !m.isEmpty else { if tree.manners.has(n) { tree.manners[n] = nil }; return }
        let old = tree.manners[n], isNew = tree.nodes[n].flags.contains(.isNew)
        if old == m { return }
        tree.manners[n] = m
        if old == nil, isNew, m.transition != nil, !tree.isQuiet { tree.arrived.append(n) }
        if let old, old.cue != m.cue, !isNew { react(n, m.reaction) }
    }
    /// Lets an element do something short.
    private mutating func react(_ n: Int32, _ r: Reaction) {
        let time = display.view.time, isCalm = display.isCalm
        tree.animate(n) { p in
            if isCalm { p.fade = Motion(.easeInOut(duration: 0.3), from: -0.5, at: time); return }
            switch r {
            case .bounce: p.grow = p.grow.kicked(.spring(duration: 0.4, bounce: 0.45), speed: 1.6, at: time)
            case .pulse: p.grow = p.grow.kicked(.spring(duration: 0.3, bounce: 0.2), speed: -1, at: time)
            case .shake: p.x = p.x.kicked(.spring(duration: 0.16, bounce: 0.88), speed: 340, at: time)
            }
        }
    }

    private mutating func setLook(_ n: Int32, _ look: Look) {
        let old = tree.nodes[n].look
        if old == look { return }
        // What is in it runs together from now on, or no longer does.
        if (look.reach > 0) != (old.reach > 0) { var c = tree.boxes[n].first; while c >= 0 { tree.repaint(c); c = tree.boxes[c].next } }
        tree.nodes[n].look = look
        tree.repaint(n)
    }

    /// Gives an element a space of its own if it moves, scrolls, is cut off or can be seen through as a whole.
    private mutating func setSpace(_ n: Int32, _ style: Style, floats: Bool) {
        let scrolls = style.box.scrolls != [], clips = style.look.clips || scrolls
        let pose = Pose(x: style.offset.x, y: style.offset.y, scale: style.scale, turn: style.turn, opacity: style.opacity), m = style.manner
        let isWhole = !scrolls && (style.motion != nil || pose != Pose() || floats || m.transition != nil || m.cue != nil || style.recedes != 0)
        guard clips || isWhole else {
            if tree.spaces.has(n) { tree.spaces[n] = nil; tree.repaintAll(in: n) }
            return
        }
        if tree.spaces[n]?.isWhole != isWhole {
            if tree.spaces.has(n) { tree.spaces[n]?.isWhole = isWhole } else { tree.spaces[n] = Space(isWhole: isWhole) }
            tree.repaintAll(in: n)
        }
        // A long line ends a little before the rim of its field.
        let inset = clips && tree.nodes[n].role == .field ? min(style.box.padding.start, style.box.padding.end) / 2 : 0
        guard let s = tree.spaces[n]?.place, (isWhole && s.pose != pose) || s.clips != clips || s.inset != inset || s.scrolls != scrolls || s.pivot != style.pivot || s.recedes != style.recedes else { return }
        let isNew = tree.nodes[n].flags.contains(.isNew), a = isNew ? nil : style.motion ?? m.transition?.entering
        let time = display.view.time, isCalm = display.isCalm, hand = tree.isInHand(n) ? tree.grip?.phase : nil
        tree.animate(n) { p in
            if isWhole { p.take(pose, a, isCalm: isCalm, in: hand, at: time) }
            p.clips = clips; p.inset = inset; p.scrolls = scrolls; p.spills = style.box.scrolls == .horizontal; p.pivot = style.pivot; p.recedes = style.recedes
        }
    }

    /// Whether an element is in front of others: next to it, or next to what it is in.
    private func isOverOthers(_ n: Int32) -> Bool {
        let p = tree.boxes[n].parent
        // Glass that runs together is all on one level.
        if p < 0 || tree.merges(n) { return false }
        if surroundings.isOver { return true }
        let a = tree.boxes[p].style.arrangement
        guard a == .stack || a == .free else { return false }
        // What isn't shown isn't behind it either, such as the other pages of a window.
        var b = tree.boxes[n].previous
        while b >= 0, tree.boxes[b].style.isDetached || tree.isAside(b) { b = tree.boxes[b].previous }
        return b >= 0
    }

    /// Says what an element is to those who don't see it.
    mutating func describe(_ n: Int32, label: String, value: String = "", state: NodeState = []) {
        var state = tree.nodes[n].state.subtracting(.declared).union(state)
        if !surroundings.isEnabled { state.insert(.disabled) }
        if tree.nodes[n].label == label, tree.nodes[n].value == value, tree.nodes[n].state == state { return }
        tree.nodes[n].label = label; tree.nodes[n].value = value; tree.nodes[n].state = state
        tree.touch(n)
    }

    // MARK: - Parts

    /// Elements that are made again by themselves when something they have read changes, without those around them.
    ///
    /// When what is around it runs, a part runs too. With `input`, only if that is another value: then the body must depend on nothing but
    /// this value and cells.
    public mutating func part(
        _ style: Style = Style(), input: some Hashable, line: UInt32 = #line, column: UInt32 = #column, _ body: @escaping (inout UI) -> Void
    ) {
        part(element(.none, line, column), style, Identity(input), body)
    }
    public mutating func part(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: @escaping (inout UI) -> Void) {
        part(element(.none, line, column), style, nil, body)
    }
    mutating func part(_ n: Int32, _ style: Style, _ input: Identity?, _ body: @escaping (inout UI) -> Void) {
        apply(style, to: n)
        if let old = tree.parts[n] {
            // With the same input, the old body says the same.
            if let input, old.input == input, old.surroundings == surroundings { if flow.needsRun(old.observer) { run(n) }; return }
            tree.parts[n] = Part(observer: old.observer, body: body, input: input, surroundings: surroundings)
        } else {
            tree.parts[n] = Part(observer: flow.addObserver(for: n), body: body, input: input, surroundings: surroundings)
        }
        run(n)
    }

    /// Runs the body of a part.
    mutating func run(_ n: Int32) {
        guard let part = tree.parts[n] else { return }
        let outer = flow.begin(part.observer), around = surroundings
        surroundings = part.surroundings
        work.parts &+= 1
        fill(n, part.body)
        surroundings = around
        flow.end(outer)
    }

    /// Runs all parts for which something has changed, outer ones first: they may do away with those in them.
    mutating func runParts() {
        while true {
            flow.takeWaiting(into: &waiting)
            if waiting.isEmpty { return }
            var due: [(depth: Int, node: Int32, observer: Int32)] = []
            for o in waiting { if let n = flow.owner(of: o), n >= 0 { due.append((tree.depth(of: n), n, o)) } }
            if due.count > 1 { due.sort { $0.depth < $1.depth } }
            for d in due where tree.parts[d.node]?.observer == d.observer && flow.needsRun(d.observer) {
                tree.writer = flow.author(of: d.observer)
                if flow.explains { explain(d.node, d.observer) } else { run(d.node) }
                tree.writer = .person
            }
        }
    }
}
