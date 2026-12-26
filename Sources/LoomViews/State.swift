// LoomViews/State.swift
// Values that views read, and how a change finds those who have read them.

import Loom
public import LoomFlow
import Synchronization

/// What is going on: whether a body is being read, what it has read so far, and which edit an action belongs to.
enum Scope {
    static var around = Around(), values = EnvironmentValues()
    private static var isReading = false, reads: [any Readable] = []
    private final class Change { var edit: Edit; init(_ e: consuming Edit) { edit = e } }
    private static var change: Change?
    /// Which of the properties of a kind of view are state.
    private static var places: [ObjectIdentifier: [Int]] = [:]
    /// State that is met while a view is hashed, and whether anybody wants to know.
    private static var met: [any Kept] = []
    nonisolated static let isMeeting = Atomic(false)

    /// Looks at values. Who is being made depends on them from now on.
    static func reading<R>(_ ui: inout UI, _ body: () -> R) -> R {
        let outer = (isReading, reads)
        isReading = true; reads = []
        values = EnvironmentValues(isNarrow: ui.isNarrowNow, isDay: ui.daylight.isDay)
        let r = body()
        for c in reads { c.read(&ui) }
        (isReading, reads) = outer
        return r
    }
    static func note(_ c: any Readable) { if isReading { reads.append(c) } }

    /// Lets what is written in an action be one step, which can be undone at once.
    static func act(_ e: inout Edit, _ body: () -> Void) {
        let c = Change(Edit(by: e.author)), outer = change
        swap(&c.edit, &e)
        change = c; body(); change = outer
        swap(&c.edit, &e)
    }
    static func write<Value>(_ cell: Cell<Value>, _ v: Value) {
        func isSame<E: Equatable>(_ old: E) -> Bool { old == v as? E }
        if let old = cell.value as? any Equatable, isSame(old) { return }
        if let change { change.edit[cell] = v; return }
        // Later, such as when an answer has come from a server.
        var e = Edit()
        e[cell] = v
        e.commit()
    }

    static func within<R>(_ a: Around, _ body: () -> R) -> R {
        let outer = around
        around = a
        defer { around = outer }
        return body()
    }

    /// Gives the state of a view the values that were kept for it.
    static func bind<V: View>(_ view: V, _ ui: inout UI) {
        let kind = ObjectIdentifier(V.self)
        if let known = places[kind], known.isEmpty { return }
        let children = Mirror(reflecting: view).children
        func at(_ i: Int) -> (any Kept)? { children[children.index(children.startIndex, offsetBy: i)].value as? any Kept }
        let mine = places[kind] ?? (0..<children.count).filter { at($0) != nil }
        places[kind] = mine
        for (i, p) in mine.enumerated() { at(p)?.bind(&ui, UInt32(i + 1)) }
    }
    /// The same without looking for properties while the program runs. The compiler has written a function that goes to all of them: the one that hashes them.
    static func bind<V: View & Hashable>(hashing view: V, _ ui: inout UI) {
        isMeeting.store(true, ordering: .relaxed)
        _ = view.hashValue
        isMeeting.store(false, ordering: .relaxed)
        let all = met
        met.removeAll(keepingCapacity: true)
        for (i, s) in all.enumerated() { s.bind(&ui, UInt32(i + 1)) }
    }
    fileprivate static func meet(_ s: any Kept) { met.append(s) }

    private static var made: UInt64 = 0
    /// A number that nothing else has.
    static func newNumber() -> UInt64 { made += 1; return made }
}

/// What views get from those around them.
struct Around {
    struct Look: Hashable { var text = TextLook.body, color: Color?, button = UI.ButtonKind.plain, room: Float = 0 }
    var look = Look()
    var key: KeyChord?
    /// Shows another page.
    var push: ((Page) -> Void)?
    /// Closes the menu that a button is in.
    var done: (() -> Void)?
}

protocol Readable { func read(_ ui: inout UI) }
extension Cell: Readable { func read(_ ui: inout UI) { _ = ui[self] } }
private protocol Kept { func bind(_ ui: inout UI, _ n: UInt32) }

/// A value that belongs to a view, and lives as long as it is there.
@propertyWrapper public struct State<Value>: Kept {
    private final class Slot { var cell: Cell<Value>; var isBound = false; init(_ v: Value) { cell = Cell(v) }; nonisolated deinit {} }
    private let slot: Slot
    private init(slot: Slot) { self.slot = slot }
    public init(wrappedValue: Value) { slot = Slot(wrappedValue) }
    public init(initialValue: Value) { slot = Slot(initialValue) }
    fileprivate func bind(_ ui: inout UI, _ n: UInt32) {
        if slot.isBound { return }
        let cell = slot.cell
        slot.cell = ui.state(cell.value, line: n, column: 0)
        slot.isBound = true
    }
    public var wrappedValue: Value {
        get { Scope.note(slot.cell); return slot.cell.value }
        nonmutating set { Scope.write(slot.cell, newValue) }
    }
    public var projectedValue: Binding<Value> { let s = self; return Binding(source: Source(slot.cell), get: { s.wrappedValue }, set: { s.wrappedValue = $0 }) }
}
extension State where Value: ExpressibleByNilLiteral { public init() { self.init(wrappedValue: nil) } }
/// State belongs to the place of a view, not to what it was made from: it makes no difference between two of them.
extension State: nonisolated Hashable {
    public nonisolated static func == (a: State, b: State) -> Bool { true }
    /// Views are hashed where they are made, which is on the main actor.
    public nonisolated func hash(into h: inout Hasher) {
        guard Scope.isMeeting.load(ordering: .relaxed) else { return }
        let s = slot
        MainActor.assumeIsolated { Scope.meet(State(slot: s)) }
    }
}

/// A value of a model, which any number of views can read and change.
///
///     @MainActor final class Shop {
///         @Shared(undoable: true) var cart: [Item] = []
///     }
@propertyWrapper public struct Shared<Value> {
    /// For those who use cells themselves.
    public let cell: Cell<Value>
    let source: Source
    public init(wrappedValue: Value, undoable: Bool = false) { cell = Cell(wrappedValue, undoable: undoable); source = Source(cell) }
    public var wrappedValue: Value {
        get { Scope.note(cell); return cell.value }
        nonmutating set { Scope.write(cell, newValue) }
    }
    public var projectedValue: Binding<Value> { let s = self; return Binding(source: source, get: { s.wrappedValue }, set: { s.wrappedValue = $0 }) }
}
extension Shared: nonisolated Hashable {
    public nonisolated static func == (a: Shared, b: Shared) -> Bool { a.source == b.source }
    public nonisolated func hash(into h: inout Hasher) { h.combine(source) }
}

/// Where a binding leads to.
nonisolated struct Source: Hashable, Sendable {
    var cell: ObjectIdentifier?, path: UInt64
    init<V>(_ c: Cell<V>) { cell = ObjectIdentifier(c); path = 0 }
    init(path: UInt64) { self.path = path }
    func part(_ p: AnyKeyPath) -> Source { var s = self, h = Hasher(); h.combine(path); h.combine(p); s.path = UInt64(truncatingIfNeeded: h.finalize()); return s }
}

/// A value that is kept elsewhere, and can be changed from here.
@propertyWrapper @dynamicMemberLookup public struct Binding<Value> {
    let source: Source, get: () -> Value, set: (Value) -> Void
    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) { self.init(source: Source(path: Scope.newNumber()), get: get, set: set) }
    init(source: Source, get: @escaping () -> Value, set: @escaping (Value) -> Void) { self.source = source; self.get = get; self.set = set }
    public static func constant(_ v: Value) -> Binding { Binding(get: { v }, set: { _ in }) }
    public var wrappedValue: Value { get { get() } nonmutating set { set(newValue) } }
    public var projectedValue: Binding { self }
    public subscript<Part>(dynamicMember path: WritableKeyPath<Value, Part>) -> Binding<Part> {
        Binding<Part>(source: source.part(path), get: { get()[keyPath: path] }, set: { var v = get(); v[keyPath: path] = $0; set(v) })
    }
}

/// Two that lead to the same value are the same. What the value is, those who read it depend on by themselves.
extension Binding: nonisolated Hashable {
    public nonisolated static func == (a: Binding, b: Binding) -> Bool { a.source == b.source }
    public nonisolated func hash(into h: inout Hasher) { h.combine(source) }
}

/// What a view can know about where it is.
public struct EnvironmentValues {
    /// Whether there is room for only one thing at a time.
    public var isNarrow = false
    /// Whether the sun is up. Ink is dark then.
    public var isDay = true
}
@propertyWrapper public struct Environment<Value> {
    private struct Width: Readable { func read(_ ui: inout UI) { _ = ui.isNarrow } }
    let path: KeyPath<EnvironmentValues, Value>, number: Int
    public init(_ path: KeyPath<EnvironmentValues, Value>) { self.path = path; number = path.hashValue }
    public var wrappedValue: Value { if path == \EnvironmentValues.isNarrow { Scope.note(Width()) }; return Scope.values[keyPath: path] }
}
extension Environment: nonisolated Hashable {
    public nonisolated static func == (a: Environment, b: Environment) -> Bool { a.number == b.number }
    public nonisolated func hash(into h: inout Hasher) { h.combine(number) }
}
