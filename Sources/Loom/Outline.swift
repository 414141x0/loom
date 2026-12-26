// Loom/Outline.swift
// The interface as those see it who don't look at pixels: VoiceOver, agents and tests.

public import LoomFlow
import LoomLayout

/// An immutable picture of what there is at an epoch. It can be read on any thread, by any number of readers.
public struct Outline: Sendable {
    public struct Element: Sendable {
        public let id: NodeID
        public let role: Role
        public let state: NodeState
        public let label: String, value: String
        /// What can be done with it: "press", "set", "scroll", and what the program has added.
        public let actions: [String]
        public let frame: UI.Frame
        /// Numbers in `elements`. All that is in it comes right after it, up to `end`.
        public let parent: Int
        public internal(set) var end: Int
        public let depth: Int
        /// When it changed last, and when something in it did.
        public let epoch: UInt32
        public let inner: UInt32
        /// When it was made. 0 for rows of a list: that one comes into sight is no news.
        public let born: UInt32
        /// Who has caused that.
        public let author: Author
    }

    public let epoch: UInt32
    public internal(set) var elements: [Element] = []
    /// Where elements are, by the numbers of their nodes.
    var places: [Int32] = []

    public func place(of id: NodeID) -> Int? {
        guard id.index >= 0, Int(id.index) < places.count, places[Int(id.index)] >= 0 else { return nil }
        let i = Int(places[Int(id.index)])
        return elements[i].id == id ? i : nil
    }
    public subscript(id: NodeID) -> Element? { place(of: id).map { elements[$0] } }

    /// Elements directly in another one.
    public func children(of i: Int) -> [Int] {
        var list: [Int] = [], c = i &+ 1
        while c < elements[i].end { list.append(c); c = elements[c].end }
        return list
    }

    /// Elements that have changed after an epoch. What hasn't is skipped as a whole, and so is what is in new ones.
    public func changes(since old: UInt32) -> [Int] {
        var list: [Int] = [], i = 0
        while i < elements.count {
            if elements[i].inner <= old { i = elements[i].end } else {
                if elements[i].epoch > old { list.append(i) }
                i = elements[i].born > old ? elements[i].end : i &+ 1
            }
        }
        return list
    }

    /// Elements whose label or value has a text in it, whatever its case.
    public func find(_ text: String, role: Role? = nil) -> [Int] {
        let wanted = text.lowercased()
        return elements.indices.filter { i in
            (role == nil || elements[i].role == role) && (elements[i].label.lowercased().contains(wanted) || elements[i].value.lowercased().contains(wanted))
        }
    }
}

extension String {
    /// Without what Foundation has for this.
    func contains(_ other: String) -> Bool {
        let a = Array(utf8), b = Array(other.utf8)
        if b.isEmpty { return true }
        if a.count < b.count { return false }
        for i in 0...a.count &- b.count where a[i] == b[0] {
            var k = 1
            while k < b.count, a[i &+ k] == b[k] { k &+= 1 }
            if k == b.count { return true }
        }
        return false
    }
}

/// Something that somebody wants to be done.
public struct Command: Sendable {
    public enum Action: Equatable, Sendable {
        case press, focus
        /// Gives a field, a toggle or a slider a value.
        case set(String)
        /// Brings a row of a list into sight, counted from 0.
        case show(row: Int)
        /// One of those that the program has added.
        case perform(String)
    }
    public var target: NodeID
    public var action: Action
    public var author: Author
    /// The epoch of what the sender has seen. The command is refused if its target has changed since.
    public var seen: UInt32?
    /// Whether the sender knows that it can't be taken back.
    public var isConfirmed: Bool

    public init(_ target: NodeID, _ action: Action, by author: Author, seen: UInt32? = nil, isConfirmed: Bool = false) {
        self.target = target; self.action = action; self.author = author; self.seen = seen; self.isConfirmed = isConfirmed
    }

    public enum Outcome: Equatable, Sendable {
        /// What comes of it can be seen in this epoch.
        case done(epoch: UInt32)
        /// The element isn't there any more.
        case gone
        /// Somebody else was quicker. This is the epoch in which the element changed.
        case changed(epoch: UInt32)
        case disabled
        /// The element can't do that.
        case unknown
        /// It can't be taken back. Send it again with `isConfirmed`.
        case needsConfirmation
    }
}

extension UI {
    /// What there is after the last update. It is made when somebody asks, and only once for all who do.
    public mutating func outline() -> Outline {
        if let o = outlined, o.epoch == epoch { return o }
        var o = Outline(epoch: epoch)
        o.elements.reserveCapacity(outlined.map { $0.elements.count &+ 16 } ?? 256)
        o.places = [Int32](repeating: -1, count: nodes.count)
        tell(root, parent: -1, depth: 0, at: .zero, &o)
        for n in overlays { tell(n, parent: 0, depth: 1, at: .zero, &o) }
        if !o.elements.isEmpty { o.elements[0].end = o.elements.count }
        outlined = o
        return o
    }

    private func tell(_ n: Int32, parent: Int, depth: Int, at: SIMD2<Double>, _ o: inout Outline) {
        let i = Int(n), corner = at + SIMD2<Double>(boxes[n].origin)
        var parent = parent, depth = depth, own = -1
        if nodes[i].role != .none {
            own = o.elements.count
            o.places[i] = Int32(truncatingIfNeeded: own)
            let label = nodes[i].label.isEmpty && nodes[i].role != .row && nodes[i].role != .window ? words(in: n) : nodes[i].label, size = boxes[n].size
            o.elements.append(Outline.Element(
                id: id(n), role: nodes[i].role, state: nodes[i].state.told, label: label, value: nodes[i].value, actions: names(n),
                frame: Frame(x: Float(corner.x), y: Float(corner.y), width: max(size.x, 0), height: max(size.y, 0)), parent: parent, end: own &+ 1, depth: depth,
                epoch: nodes[i].epoch, inner: nodes[i].inner, born: nodes[i].born, author: nodes[i].author))
            parent = own; depth &+= 1
        }
        var inside = corner
        if nodes[i].space >= 0, let s = spaces.all[Int(nodes[i].space)], !s.isWhole { inside -= s.scroll }
        // The text of a button is told already.
        let isLeaf = nodes[i].role == .button && !nodes[i].label.isEmpty
        var c = boxes[n].first
        while c >= 0 {
            if !isLeaf, nodes[Int(c)].flags.isDisjoint(with: [.isOverlay, .isOut]), !boxes[c].isSkipped { tell(c, parent: parent, depth: depth, at: inside, &o) }
            c = boxes[c].next
        }
        if own >= 0 { o.elements[own].end = o.elements.count }
    }

    /// All texts in an element, one after another.
    private func words(in n: Int32) -> String {
        var s = "", pending = [n]
        while let i = pending.popLast() {
            if nodes[Int(i)].text >= 0, let t = texts.all[Int(nodes[Int(i)].text)] { s += s.isEmpty ? t.string : " " + t.string }
            var c = boxes[i].last
            while c >= 0 { if !boxes[c].isSkipped, !nodes[Int(c)].flags.contains(.isOut) { pending.append(c) }; c = boxes[c].previous }
        }
        return s
    }

    private func names(_ n: Int32) -> [String] {
        var list: [String] = []
        if let a = action(n) {
            if a.press != nil { list.append("press") }
            if a.set != nil { list.append("set") }
            for x in a.named { list.append(x.name) }
        }
        if nodes[Int(n)].list >= 0 { list.append("show") }
        return list
    }

    // MARK: - Commands

    /// Does what somebody wants. What comes of it is there after the next update.
    public mutating func apply(_ c: Command) -> Command.Outcome {
        guard isAlive(c.target) else { return .gone }
        let n = c.target.index, i = Int(n)
        if let seen = c.seen, nodes[i].epoch > seen { return .changed(epoch: nodes[i].epoch) }
        if nodes[i].state.contains(.disabled) { return .disabled }
        if nodes[i].state.contains(.grave), !c.isConfirmed, c.author != .person { return .needsConfirmation }
        let a = action(n), label = nodes[i].label
        switch c.action {
        case .press:
            guard a?.press != nil else { return .unknown }
            press(n, by: c.author)
        case .focus:
            guard nodes[i].flags.contains(.canFocus) else { return .unknown }
            focus(on: n)
        case .set(let v):
            guard let set = a?.set else { return .unknown }
            perform(by: c.author) { $0.name = label; set(v, &$0) }
        case .show(let row):
            guard nodes[i].list >= 0 else { return .unknown }
            show(row: row, of: n)
        case .perform(let name):
            guard let body = a?.named.first(where: { $0.name == name })?.body else { return .unknown }
            perform(by: c.author) { $0.name = name; body(&$0) }
        }
        return .done(epoch: epoch &+ 1)
    }

    /// Describes rows of a list without showing them.
    public mutating func describe(rows: Range<Int>, of list: NodeID) -> Outline? {
        guard isAlive(list), nodes[Int(list.index)].list >= 0, let l = lists.all[Int(nodes[Int(list.index)].list)] else { return nil }
        let rows = rows.clamped(to: 0..<l.heights.count), theme = parts.all[Int(nodes[Int(root)].part)]?.surroundings.theme, locale = locale0.value
        var other = UI(fonts: setter.fonts) { _ in }
        // What is only described doesn't have to run again.
        other.flow.isRecording = false
        if let theme { other.surroundings.theme = theme }
        other.locale0.set(locale); other.catalog = catalog
        other.surroundings.isMirrored = locale.isRightToLeft
        other.fill(other.root) { ui in
            for i in rows {
                ui.with(id: i) { ui in
                    let r = ui.element(.row, 0, 2)
                    ui.describe(r, label: "", value: "\(i &+ 1)")
                    ui.fill(r) { ui in l.row(&ui, i) }
                }
            }
        }
        return other.outline()
    }
}
