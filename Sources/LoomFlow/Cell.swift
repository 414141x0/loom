// LoomFlow/Cell.swift
// Values in the graph, and changes to them.

/// A value that others depend on.
///
///     let count = Cell(0)
///     ui.text("\(ui[count])")
///     ui.button("Add") { edit in edit[count] += 1 }
///
/// Any number of interfaces can read it, all on the thread that owns it.
public final class Cell<Value> {
    public internal(set) var value: Value
    /// Its number in the first flow that has read it, and in others.
    private var first: Seat?, others: [Seat] = []
    /// Whether changes to it can be taken back.
    let isUndoable: Bool
    /// Whether a new value may be taken for the old one, so that writing it changes nothing.
    let isSame: ((Value, Value) -> Bool)?

    /// - Parameter undoable: Whether changes to it can be taken back.
    public init(_ value: Value, undoable: Bool = false) { self.value = value; isUndoable = undoable; isSame = nil }
    /// Writing the same value again changes nothing.
    public init(_ value: Value, undoable: Bool = false) where Value: Equatable {
        self.value = value; isUndoable = undoable; isSame = { $0 == $1 }
    }

    /// Before anybody has read it.
    package func set(_ v: Value) { value = v }
    deinit { if let first { first.home.released.append(first.number) }; for s in others { s.home.released.append(s.number) } }

    func number(in flow: inout Flow) -> Int32 {
        if let first {
            if first.home === flow.home { return first.number }
            for s in others where s.home === flow.home { return s.number }
        }
        let s = Seat(home: flow.home, number: flow.addSource())
        if first == nil || first?.home.isGone == true { first = s } else { others.removeAll { $0.home.isGone }; others.append(s) }
        return s.number
    }
    func number(knownIn flow: borrowing Flow) -> Int32? {
        if let first, first.home === flow.home { return first.number }
        for s in others where s.home === flow.home { return s.number }
        return nil
    }
    /// Everywhere it has been read.
    func addSeats(to list: inout [Seat]) {
        guard let first else { return }
        if let l = list.last, l.home === first.home, l.number == first.number, others.isEmpty { return }
        list.append(first); list.append(contentsOf: others)
    }
}

/// A value that is computed from others, once for all who read it.
///
///     let total = Rule { flow in flow[prices].reduce(0, +) }
///
/// Who reads it isn't bothered by changes that lead to the same result.
public final class Rule<Value> {
    /// Each flow has its own value: what is up to date in one may not be in another.
    private final class Known { let home: Home; var number: Int32 = -1; var value: Value?; init(_ h: Home) { home = h } }
    private var known: [Known] = []
    let compute: (inout Flow) -> Value
    let isSame: (Value, Value) -> Bool

    public init(_ compute: @escaping (inout Flow) -> Value) where Value: Equatable { self.compute = compute; isSame = { $0 == $1 } }
    /// - Parameter isSame: Whether a new value may be taken for the old one.
    public init(isSame: @escaping (Value, Value) -> Bool, _ compute: @escaping (inout Flow) -> Value) {
        self.compute = compute; self.isSame = isSame
    }

    func value(in flow: inout Flow) -> Value {
        let k: Known
        if let i = known.firstIndex(where: { $0.home === flow.home }) { k = known[i] } else {
            known.removeAll { $0.home.isGone }
            let new = Known(flow.home)
            // The flow keeps the rule while something depends on it.
            new.number = flow.addRule({ [self] flow in
                let v = compute(&flow)
                if let old = new.value, isSame(old, v) { return false }
                new.value = v
                return true
            }, forget: { [self] in known.removeAll { $0 === new } })
            known.append(new); k = new
        }
        flow.refresh(k.number)
        flow.read(k.number)
        guard let v = k.value else { fatalError("A rule can't depend on itself") }
        flow.forgetIfUnread(k.number)
        return v
    }
}

extension Flow {
    /// The value of a cell. What runs now will depend on it.
    public subscript<Value>(_ cell: Cell<Value>) -> Value {
        mutating get {
            if isRecording { let n = cell.number(in: &self); read(n) }
            return cell.value
        }
    }

    /// The value of a rule, computed again if something it is made from has changed.
    public subscript<Value>(_ rule: Rule<Value>) -> Value {
        mutating get {
            // Without a trace, nothing is known about what it is made from.
            isRecording ? rule.value(in: &self) : rule.compute(&self)
        }
    }

    /// Who has written a cell last.
    public func author<Value>(of cell: Cell<Value>) -> Author { cell.number(knownIn: self).map { author(of: $0) } ?? .person }

    /// Makes the changes of an edit known. All of them are seen together.
    public mutating func commit(_ edit: borrowing Edit) {
        for s in edit.changed {
            if s.home === home { changed(s.number, by: edit.author); continue }
            if !s.home.isGone { s.home.changes.append((s.number, edit.author)); s.home.wake?() }
        }
    }
}

/// Changes that belong together: they are seen at once, and are undone at once.
public struct Edit: ~Copyable {
    public let author: Author
    /// Cells that somebody has read, by their numbers there.
    var changed: [Seat] = []
    /// How to take the changes back, the last one first.
    var past: [(inout Edit) -> Void] = []
    /// What to call it when it can be undone.
    public var name = ""

    public init(by author: Author = .person) { self.author = author }

    /// Makes the changes known to all who have read the cells, when no interface is at hand. They come with the next frame.
    public consuming func commit() {
        for s in changed where !s.home.isGone { s.home.changes.append((s.number, author)); s.home.wake?() }
    }

    public var isEmpty: Bool { changed.isEmpty }
    public var isUndoable: Bool { !past.isEmpty }

    private mutating func write<Value>(_ cell: Cell<Value>, _ new: Value) {
        if let isSame = cell.isSame, isSame(cell.value, new) { return }
        if cell.isUndoable {
            let old = cell.value
            past.append { $0.write(cell, old) }
        }
        cell.value = new
        cell.addSeats(to: &changed)
    }

    public subscript<Value>(_ cell: Cell<Value>) -> Value {
        get { cell.value }
        set { write(cell, newValue) }
    }
}

/// What was done, to go back and forth in it.
public struct History: ~Copyable {
    private struct Step { var name: String, author: Author, changes: [(inout Edit) -> Void] }
    private var past: [Step] = [], future: [Step] = []
    public var limit = 1000

    public init() {}
    /// The name of what would be undone or redone next.
    public var undoName: String? { past.last?.name }
    public var redoName: String? { future.last?.name }

    /// Keeps an edit, if there is something in it that can be undone.
    public mutating func keep(_ edit: borrowing Edit) {
        guard edit.isUndoable else { return }
        past.append(Step(name: edit.name, author: edit.author, changes: edit.past))
        if past.count > limit { past.removeFirst(past.count &- limit) }
        future.removeAll()
    }

    /// Takes the last step back. With `author`, only if it was theirs.
    public mutating func undo(by author: Author? = nil) -> Edit? { Self.step(from: &past, to: &future, author) }
    public mutating func redo(by author: Author? = nil) -> Edit? { Self.step(from: &future, to: &past, author) }

    private static func step(from: inout [Step], to: inout [Step], _ author: Author?) -> Edit? {
        guard let s = from.last, author == nil || s.author == author else { return nil }
        from.removeLast()
        var edit = Edit(by: s.author)
        edit.name = s.name
        for change in s.changes.reversed() { change(&edit) }
        to.append(Step(name: s.name, author: s.author, changes: edit.past))
        return edit
    }
}
