// Loom/UI.swift
// An interface: its elements, and the calls that make them.

public import FontLayout
import FontShaper
public import LoomFlow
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
/// Everything here is on one thread. Others read an `Outline` and send commands.
public struct UI: ~Copyable {
    public internal(set) var flow = Flow()
    public internal(set) var history = History()
    var boxes = Boxes()
    var nodes: [Node] = []
    var parts = Slots<Part>(), actions = Slots<Actions>(), texts = Slots<TextBlock>(), kept = Slots<Kept>()
    var spaces = Slots<Space>(), fields = Slots<Field>(), lists = Slots<List>(), arts = Slots<Art>()
    /// Elements that want to know how large they are.
    var readers: [(node: NodeID, size: Cell<SIMD2<Float>>)] = []
    /// Elements that are kept from now on, or shown again.
    var turned: [Int32] = []
    var setter: TextSetter
    var painter = Painter()
    /// Detached boxes that are shown over all others, the last one on top.
    var overlays: [Int32] = []
    let root: Int32
    let locale0 = Cell(Locale()), narrow0 = Cell(false)
    /// Texts in other languages.
    public var catalog = Catalog()

    /// The light everything is seen in.
    public private(set) var daylight = Daylight(sun: Sun(altitude: 38, azimuth: 150))
    var glazier = Glazier()
    /// Glass over something else than what it is in, in the order in which it came.
    var floats: [Int32] = []

    // Where the next element goes.
    var parent: Int32 = -1, cursor: Int32 = -1, prefix: UInt64 = 0
    var remaining: [UInt64: Int32]?
    /// Whose change led to what runs now.
    var writer = Author.person
    /// Whether what is made now is no news to anybody.
    var isQuiet = false
    var surroundings = Surroundings()

    // What goes on.
    public internal(set) var width: Float = 0, height: Float = 0, scale: Float = 1
    public internal(set) var time = 0.0
    var focus = NodeID(index: -1, generation: 0), showsFocus = false
    var pointer = Pointer()
    /// Counts the times that something could be told about has changed.
    public internal(set) var epoch: UInt32 = 1
    var outlined: Outline?
    var needsPaint = true, needsSpaces = true
    var records: [SpaceRecord] = [], moves = false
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
        root = boxes.make()
        nodes.append(Node())
        nodes[0].role = .window
        nodes[0].part = parts.add(Part(node: root, observer: flow.addObserver(for: root), body: body, input: nil, surroundings: Surroundings(), prefix: 0))
        var s = BoxStyle()
        s.align = .stretch
        boxes.setStyle(root, s)
        run(0)
    }

    // MARK: - Values

    /// The value of a cell. The part that runs now depends on it.
    public subscript<Value>(_ cell: Cell<Value>) -> Value { mutating get { flow[cell] } }
    public subscript<Value>(_ rule: Rule<Value>) -> Value { mutating get { flow[rule] } }

    /// A value that lives as long as the element that is being made: what is open, what was typed so far.
    public mutating func state<Value>(_ initial: @autoclosure () -> Value, line: UInt32 = #line, column: UInt32 = #column) -> Cell<Value> {
        let key = key(line, column)
        var i = nodes[Int(parent)].kept
        while i >= 0, let k = kept.all[Int(i)] {
            if k.key == key, let cell = k.object as? Cell<Value> { return cell }
            i = k.next
        }
        let cell = Cell(initial())
        nodes[Int(parent)].kept = kept.add(Kept(key: key, object: cell, next: nodes[Int(parent)].kept))
        return cell
    }

    /// Changes something from outside, such as when an answer has come from a server.
    public mutating func edit(by author: Author = .person, _ body: (inout Edit) -> Void) {
        var e = Edit(by: author)
        body(&e)
        flow.commit(e)
        history.keep(e)
    }
    /// Takes the last step back. With `author`, only if it was theirs. Returns whether there was one.
    @discardableResult
    public mutating func undo(by author: Author? = nil) -> Bool { if let e = history.undo(by: author) { flow.commit(e); return true }; return false }
    @discardableResult
    public mutating func redo(by author: Author? = nil) -> Bool { if let e = history.redo(by: author) { flow.commit(e); return true }; return false }

    /// The colours at the place where the next element goes.
    public var theme: Theme { surroundings.theme }

    /// Lets the hour change. Glass and sky follow without any element being made again, but twice a day the ink changes too.
    public mutating func setDaylight(_ d: Daylight) {
        if d == daylight { return }
        let isOther = d.isDay != daylight.isDay
        daylight = d
        glazier.isStale = true
        if isOther { setTheme { $0 = Theme(isLight: !d.isDay, accent: $0.accent, danger: $0.danger) } }
    }
    /// The colours of what is most important and of what can't be taken back.
    public mutating func setAccent(_ accent: Color, danger: Color? = nil) { setTheme { $0.accent = accent; if let danger { $0.danger = danger } } }
    private mutating func setTheme(_ change: (inout Theme) -> Void) {
        guard var part = parts.all[Int(nodes[Int(root)].part)] else { return }
        change(&part.surroundings.theme)
        parts.all[Int(nodes[Int(root)].part)] = part
        flow.stale(part.observer)
        repaintAll()
    }
    /// Room at the edges that belongs to somebody else, such as a camera or the buttons of a window. The sky goes on behind them.
    public mutating func setInsets(_ e: Edges) {
        var s = boxes[root].style
        if s.padding == e { return }
        s.padding = e
        boxes.setStyle(root, s)
        needsPaint = true
    }
    /// Whether there is room for only one thing at a time, on a phone or in a small window. This, not the platform, is what a layout should go by.
    public var isNarrow: Bool { mutating get { flow[narrow0] } }
    // MARK: - Elements

    struct Outer { var parent: Int32, cursor: Int32, prefix: UInt64, remaining: [UInt64: Int32]? }

    /// Mixes numbers so that others give others.
    @inline(__always) func mix(_ a: UInt64, _ b: UInt64) -> UInt64 {
        var x = (a ^ b) &* 0x9E37_79B9_7F4A_7C15
        x ^= x &>> 32
        return x &* 0xD6E8_FEB8_6659_FD93
    }
    @inline(__always) func key(_ line: UInt32, _ column: UInt32) -> UInt64 { mix(prefix, UInt64(line) &<< 20 | UInt64(column)) | 1 }

    /// Tells elements in a loop apart, so that they stay the same when the order changes.
    ///
    ///     for file in files { ui.with(id: file.id) { ui in … } }
    public mutating func with(id: some Hashable, _ body: (inout UI) -> Void) {
        let outer = prefix
        prefix = mix(prefix, hash(id))
        body(&self)
        prefix = outer
    }
    func hash(_ v: some Hashable) -> UInt64 { UInt64(truncatingIfNeeded: v.hashValue) }

    /// The element for a call: the one that was there, or a new one.
    mutating func element(_ role: Role, _ line: UInt32, _ column: UInt32) -> Int32 {
        let key = key(line, column)
        work.elements &+= 1
        if cursor >= 0 {
            if nodes[Int(cursor)].key == key { let n = cursor; cursor = boxes[n].next; return n }
            if let n = find(key) {
                boxes.detach(n)
                boxes.insert(n, into: parent, before: cursor)
                markPath(parent); touch(parent)
                return n
            }
        }
        let n = boxes.make(mirrored: surroundings.isMirrored)
        if Int(n) == nodes.count { nodes.append(Node()) } else {
            let g = nodes[Int(n)].generation
            nodes[Int(n)] = Node()
            nodes[Int(n)].generation = g &+ 1
        }
        nodes[Int(n)].key = key; nodes[Int(n)].role = role; nodes[Int(n)].born = isQuiet ? 0 : epoch &+ 1
        boxes.insert(n, into: parent, before: cursor)
        work.made &+= 1
        repaint(n); touch(n)
        return n
    }

    /// Looks for an element among those that weren't called yet.
    private mutating func find(_ key: UInt64) -> Int32? {
        if let i = remaining?[key], boxes.isUsed(i), boxes[i].parent == parent { remaining?[key] = nil; return i }
        if remaining != nil { return nil }
        var i = cursor, n = 0
        while i >= 0, n < 8 { if nodes[Int(i)].key == key { return i }; i = boxes[i].next; n &+= 1 }
        if i < 0 { return nil }
        var all: [UInt64: Int32] = [:]
        while i >= 0 { if all[nodes[Int(i)].key] == nil { all[nodes[Int(i)].key] = i }; i = boxes[i].next }
        let found = all.removeValue(forKey: key)
        remaining = all
        return found
    }

    /// Makes elements that are in another one.
    mutating func fill(_ n: Int32, _ body: (inout UI) -> Void) {
        let outer = Outer(parent: parent, cursor: cursor, prefix: prefix, remaining: remaining), around = surroundings.theme, isOver = surroundings.isOver
        surroundings.isOver = nodes[Int(n)].look.glass == nil && isOverOthers(n)
        // Texts on glass are written in the ink that can be read on it.
        if let g = nodes[Int(n)].look.glass { surroundings.theme = Theme(isLight: glazier.hasLightInk(g, isDay: daylight.isDay), accent: around.accent, danger: around.danger) }
        parent = n; cursor = boxes[n].first; prefix = 0; remaining = nil
        body(&self)
        // Those that weren't called aren't there any more.
        while cursor >= 0 { let next = boxes[cursor].next; remove(cursor); cursor = next }
        parent = outer.parent; cursor = outer.cursor; prefix = outer.prefix; remaining = outer.remaining
        surroundings.theme = around; surroundings.isOver = isOver
        adopt(n)
    }

    /// Lets those around something take all the room, or no longer, as it does.
    private mutating func adopt(_ n: Int32) {
        var n = n
        while n >= 0, nodes[Int(n)].hugs {
            var s = boxes[n].style, wide = false, high = false, c = boxes[n].first
            while c >= 0 {
                let k = boxes[c].style
                if !k.isDetached, !k.isExtra { wide = wide || k.width.isFill; high = high || k.height.isFill }
                c = boxes[c].next
            }
            let old = nodes[Int(n)].flags
            // Only what nobody has said is taken over.
            func take(_ l: inout Length, _ flag: Node.Flags, _ fills: Bool) {
                if fills, l == .fit { l = .fill; nodes[Int(n)].flags.insert(flag) } else if !fills, nodes[Int(n)].flags.contains(flag) { l = .fit; nodes[Int(n)].flags.remove(flag) }
            }
            take(&s.width, .fillsWidth, wide); take(&s.height, .fillsHeight, high)
            if nodes[Int(n)].flags == old { return }
            boxes.setStyle(n, s, mirrored: boxes[n].isMirrored)
            n = boxes[n].parent
            // The one that is being made looks at all that is in it when it is done.
            if n == parent { return }
        }
    }

    /// What glass is in, as far as running together goes.
    func cluster(of n: Int32) -> Int32 {
        var p = boxes[n].parent
        while p >= 0, nodes[Int(p)].isWrapper { p = boxes[p].parent }
        return p
    }

    /// Like `with(id:)`, for places that are known by number.
    package mutating func at(_ place: Int, _ body: (inout UI) -> Void) {
        let outer = prefix
        prefix = mix(prefix, UInt64(truncatingIfNeeded: place &+ 1))
        body(&self)
        prefix = outer
    }
    /// How the element that is being made arranges what is in it.
    package var arrangement: Arrangement { boxes[parent].style.arrangement }
    /// Whether there is room for only one thing at a time, without anything depending on it.
    package var isNarrowNow: Bool { narrow0.value }

    mutating func remove(_ n: Int32) {
        markPath(boxes[n].parent); touch(boxes[n].parent)
        boxes.detach(n)
        var pending = [n]
        while let i = pending.popLast() {
            var c = boxes[i].first
            while c >= 0 { pending.append(c); c = boxes[c].next }
            let node = nodes[Int(i)]
            if node.part >= 0 { if let p = parts.all[Int(node.part)] { flow.remove(p.observer) }; parts.remove(node.part) }
            if node.actions >= 0 { actions.remove(node.actions) }
            if node.text >= 0 { texts.remove(node.text) }
            if node.space >= 0 { spaces.remove(node.space); needsSpaces = true }
            if node.field >= 0 { fields.remove(node.field) }
            if node.list >= 0 { lists.remove(node.list) }
            if node.art >= 0 { forget(arts.all[Int(node.art)]?.drawn); arts.remove(node.art) }
            if node.pane >= 0 { glazier.panes.remove(node.pane); needsSpaces = true }
            if node.flags.contains(.floats) { floats.removeAll { $0 == i } }
            if node.flags.contains(.isOverlay) { overlays.removeAll { $0 == i }; needsPaint = true }
            var k = node.kept
            while k >= 0, let v = kept.all[Int(k)] { kept.remove(k); k = v.next }
            nodes[Int(i)].key = 0
            nodes[Int(i)].generation &+= 1
            boxes.release(i)
            work.removed &+= 1
        }
    }

    public func isAlive(_ id: NodeID) -> Bool { boxes.isUsed(id.index) && nodes[Int(id.index)].generation == id.generation }
    func id(_ n: Int32) -> NodeID { NodeID(index: n, generation: nodes[Int(n)].generation) }

    // MARK: - Changes to elements

    /// Something about an element that others are told is different now.
    mutating func touch(_ n: Int32) {
        guard n >= 0 else { return }
        if isQuiet { outlined = nil; return }
        nodes[Int(n)].epoch = epoch &+ 1
        nodes[Int(n)].author = writer
        var i = n
        while i >= 0, nodes[Int(i)].inner != epoch &+ 1 { nodes[Int(i)].inner = epoch &+ 1; i = boxes[i].parent }
    }
    mutating func repaint(_ n: Int32) {
        if nodes[Int(n)].flags.contains(.repaint) { return }
        nodes[Int(n)].flags.insert(.repaint)
        painter.waiting.append(n)
    }
    mutating func markPath(_ n: Int32) {
        needsPaint = true
        var i = n
        while i >= 0, !nodes[Int(i)].flags.contains(.path) { nodes[Int(i)].flags.insert(.path); i = boxes[i].parent }
    }
    mutating func repaintAll() { nodes[Int(root)].flags.insert(.force); for o in overlays { nodes[Int(o)].flags.insert(.force) }; needsPaint = true }

    mutating func apply(_ style: Style, to n: Int32) {
        let i = Int(n)
        var box = style.box
        if style.hugs {
            if box.width == .fit, nodes[i].flags.contains(.fillsWidth) { box.width = .fill }
            if box.height == .fit, nodes[i].flags.contains(.fillsHeight) { box.height = .fill }
        }
        boxes.setStyle(n, box, mirrored: surroundings.isMirrored)
        nodes[i].hugs = style.hugs; nodes[i].isWrapper = style.isWrapper
        if nodes[i].look != style.look {
            let clips = style.look.clips || style.box.scrolls != []
            if clips != (nodes[i].look.clips || nodes[i].space >= 0) { nodes[i].flags.insert(.force); markPath(n) }
            // What is in it runs together from now on, or no longer does.
            if (style.look.reach > 0) != (nodes[i].look.reach > 0) { var c = boxes[n].first; while c >= 0 { repaint(c); c = boxes[c].next } }
            nodes[i].look = style.look
            repaint(n)
        }
        nodes[i].motion = style.motion
        if surroundings.theme.isLight != nodes[i].flags.contains(.hasLightInk) { nodes[i].flags.formSymmetricDifference(.hasLightInk) }
        // Glass that is laid over others floats, unless hardly anything can be seen through it.
        let floats = (style.look.glass?.frost ?? 9) < 1.5 && style.box.scrolls == [] && (nodes[i].role == .popover || isOverOthers(n))
        if floats != nodes[i].flags.contains(.floats) {
            nodes[i].flags.formSymmetricDifference(.floats)
            if floats { self.floats.append(n) } else { self.floats.removeAll { $0 == n } }
            nodes[i].flags.insert(.force); markPath(n)
        }
        let isWhole = style.motion != nil || style.opacity != 1 || floats, needsSpace = style.box.scrolls != [] || style.look.clips || isWhole
        if needsSpace, nodes[i].space < 0 {
            nodes[i].space = spaces.add(Space(node: n, isWhole: isWhole))
            nodes[i].flags.insert(.force); markPath(n)
        } else if needsSpace, spaces.all[Int(nodes[i].space)]?.isWhole != isWhole {
            spaces.all[Int(nodes[i].space)]?.isWhole = isWhole
            nodes[i].flags.insert(.force); markPath(n)
        } else if !needsSpace, nodes[i].space >= 0 {
            spaces.remove(nodes[i].space); nodes[i].space = -1
            nodes[i].flags.insert(.force); markPath(n)
        }
        if needsSpace, let s = spaces.all[Int(nodes[i].space)], s.opacity != style.opacity || s.clips != (style.look.clips || style.box.scrolls != []) {
            if let spring = style.motion, s.opacity != style.opacity, !nodes[i].flags.contains(.isNew) {
                let now = s.fade ?? Motion(spring: spring, start: time, value: 0, speed: 0)
                spaces.all[Int(nodes[i].space)]?.fade = now.moved(by: Double(s.opacity - style.opacity), at: time)
            }
            spaces.all[Int(nodes[i].space)]?.opacity = style.opacity
            spaces.all[Int(nodes[i].space)]?.clips = style.look.clips || style.box.scrolls != []
            needsSpaces = true
        }
    }

    /// Whether an element is in front of others: next to it, or next to what it is in.
    private func isOverOthers(_ n: Int32) -> Bool {
        let p = boxes[n].parent
        // Glass that runs together is all on one level.
        guard p >= 0 else { return false }
        let k = cluster(of: n)
        if k >= 0, nodes[Int(k)].look.reach > 0 { return false }
        if surroundings.isOver { return true }
        guard boxes[n].previous >= 0 else { return false }
        return boxes[p].style.arrangement == .stack || boxes[p].style.arrangement == .free
    }

    mutating func describe(_ n: Int32, label: String, value: String = "", state: NodeState = []) {
        let i = Int(n)
        var state = state
        if !surroundings.isEnabled { state.insert(.disabled) }
        let own = nodes[i].state.subtracting([.disabled, .selected, .on, .grave]).union(state)
        if nodes[i].label != label || nodes[i].value != value || nodes[i].state != own {
            nodes[i].label = label; nodes[i].value = value; nodes[i].state = own
            touch(n)
        }
    }

    mutating func setActions(_ n: Int32, _ a: Actions) {
        if nodes[Int(n)].actions >= 0 { actions.all[Int(nodes[Int(n)].actions)] = a } else { nodes[Int(n)].actions = actions.add(a) }
    }

    // MARK: - Parts

    /// Elements that are made again by themselves when something they have read changes, without those around them.
    ///
    /// When what is around it runs, a part runs too. With `input`, only if that is another value: then the body must depend on nothing but
    /// this value and cells.
    public mutating func part(_ style: Style = Style(), input: some Hashable, line: UInt32 = #line, column: UInt32 = #column, _ body: @escaping (inout UI) -> Void) {
        let h = hash(input)
        part(element(.none, line, column), style, h, body)
    }
    public mutating func part(_ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column, _ body: @escaping (inout UI) -> Void) {
        part(element(.none, line, column), style, nil, body)
    }
    mutating func part(_ n: Int32, _ style: Style, _ input: UInt64?, _ body: @escaping (inout UI) -> Void) {
        apply(style, to: n)
        let p = nodes[Int(n)].part
        if p < 0 {
            nodes[Int(n)].part = parts.add(Part(node: n, observer: flow.addObserver(for: n), body: body, input: input, surroundings: surroundings, prefix: 0))
            run(nodes[Int(n)].part)
            return
        }
        guard let old = parts.all[Int(p)] else { return }
        // With the same input, the old body says the same.
        if let input, old.input == input, old.surroundings == surroundings {
            if flow.needsRun(old.observer) { run(p) }
            return
        }
        parts.all[Int(p)]?.body = body; parts.all[Int(p)]?.input = input; parts.all[Int(p)]?.surroundings = surroundings
        run(p)
    }

    mutating func run(_ p: Int32) {
        guard let part = parts.all[Int(p)] else { return }
        let outer = flow.begin(part.observer), around = surroundings
        surroundings = part.surroundings
        work.parts &+= 1
        fill(part.node, part.body)
        surroundings = around
        flow.end(outer)
    }

    /// Runs all parts for which something has changed, outer ones first: they may do away with those in them.
    mutating func runParts() {
        while true {
            let waiting = flow.takeWaiting()
            if waiting.isEmpty { return }
            var due: [(depth: Int, part: Int32)] = []
            for o in waiting {
                guard let n = flow.owner(of: o), n >= 0 else { continue }
                var depth = 0, i = n
                while i >= 0 { depth &+= 1; i = boxes[i].parent }
                due.append((depth, nodes[Int(n)].part))
            }
            if due.count > 1 { due.sort { $0.depth < $1.depth } }
            for d in due {
                guard let part = parts.all[Int(d.part)], flow.needsRun(part.observer) else { continue }
                writer = flow.author(of: part.observer)
                run(d.part)
                writer = .person
            }
        }
    }
}
