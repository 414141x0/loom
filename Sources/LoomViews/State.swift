// LoomViews/State.swift
// Values that views read and write.

public import LoomFlow
public import Loom
public import LocaleKit
import LoomFoundation
public import LoomLight

/// A value that belongs to a view, and lives as long as the view is there.
///
///     struct Counter: View {
///         @State private var count = 0
///         var body: some View { Button("\(count)") { count += 1 } }
///     }
///
/// Views are values that come and go, so their state is kept elsewhere. It is found again by where it is declared.
@propertyWrapper public struct State<Value> {
    /// Copies of a view share this, so that an action that runs later finds what the body has found.
    private final class Link {
        let place: Identity
        var first: Cell<Value>?, found: Cell<Value>?
        init(_ place: Identity, _ first: Cell<Value>) { self.place = place; self.first = first }
        nonisolated deinit {}
    }
    private let link: Link

    private init(_ first: Cell<Value>, _ line: UInt32, _ column: UInt32) { link = Link(Identity.root.adding(line: line, column: column), first) }
    public init(wrappedValue: Value, file: String = #fileID, line: UInt32 = #line, column: UInt32 = #column) {
        self.init(Cell(wrappedValue, file: file, line: line), line, column)
    }
    /// Writing the same value again changes nothing.
    public init(wrappedValue: Value, file: String = #fileID, line: UInt32 = #line, column: UInt32 = #column) where Value: Equatable {
        self.init(Cell(wrappedValue, file: file, line: line), line, column)
    }

    private var cell: Cell<Value> {
        if let c = link.found { return c }
        guard let first = link.first else { fatalError("A state has either a first value or a place") }
        // Outside of a view and its actions, there is only the first value.
        guard let store = Scope.around.store ?? Scope.store else { return first }
        let c = store.cell(at: link.place) { first }
        link.found = c; link.first = nil
        return c
    }
    public var wrappedValue: Value { get { cell.read() } nonmutating set { Scope.write(cell, newValue) } }
    public var projectedValue: Binding<Value> { Binding(cell) }
}
extension State where Value: ExpressibleByNilLiteral {
    public init(file: String = #fileID, line: UInt32 = #line, column: UInt32 = #column) { self.init(wrappedValue: nil, file: file, line: line, column: column) }
}
/// State belongs to the place of a view, not to what the view was made from: it makes no difference between two of them.
extension State: nonisolated Hashable {
    public nonisolated static func == (a: State, b: State) -> Bool { true }
    public nonisolated func hash(into h: inout Hasher) {}
}

extension Cell {
    /// The value. The body that is being read depends on it.
    fileprivate func read() -> Value { Scope.note(self); return value }
    /// For models that say themselves when they have changed.
    package func note() { Scope.note(self) }
    package func write(_ v: Value) { Scope.write(self, v) }
}

/// A value of a model, which any number of views can read and change.
///
///     final class Shop {
///         @Shared(undoable: true) var cart: [Item] = []
///     }
@propertyWrapper public struct Shared<Value> {
    /// For those who use cells themselves.
    public let cell: Cell<Value>
    private let source: Source
    private init(_ c: Cell<Value>) { cell = c; source = Source(c) }
    /// - Parameter undoable: Whether changes to it can be taken back.
    public init(wrappedValue: Value, undoable: Bool = false, file: String = #fileID, line: UInt32 = #line) {
        self.init(Cell(wrappedValue, undoable: undoable, file: file, line: line))
    }
    /// Writing the same value again changes nothing.
    public init(wrappedValue: Value, undoable: Bool = false, file: String = #fileID, line: UInt32 = #line) where Value: Equatable {
        self.init(Cell(wrappedValue, undoable: undoable, file: file, line: line))
    }
    public var wrappedValue: Value { get { cell.read() } nonmutating set { Scope.write(cell, newValue) } }
    public var projectedValue: Binding<Value> { Binding(cell) }
}
extension Shared: nonisolated Hashable {
    public nonisolated static func == (a: Shared, b: Shared) -> Bool { a.source == b.source }
    public nonisolated func hash(into h: inout Hasher) { h.combine(source) }
}

/// A value that is kept elsewhere, and can be changed from here.
#if !hasFeature(Embedded)
@dynamicMemberLookup
#endif
@propertyWrapper public struct Binding<Value> {
    private let source: Source
    private let get: () -> Value, set: (Value) -> Void

    private init(_ source: Source, get: @escaping () -> Value, set: @escaping (Value) -> Void) {
        self.source = source; self.get = get; self.set = set
    }
    /// - Parameters:
    ///   - get: Reads the value.
    ///   - set: Is given the new value.
    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) { self.init(Source(number: Scope.nextNumber()), get: get, set: set) }
    /// To a value that is kept in a cell.
    public init(_ cell: Cell<Value>) { self.init(Source(cell), get: { cell.read() }, set: { Scope.write(cell, $0) }) }
    public static func constant(_ v: Value) -> Binding { Binding(get: { v }, set: { _ in }) }

    public var wrappedValue: Value { get { get() } nonmutating set { set(newValue) } }
    public var projectedValue: Binding { self }

    /// A part of the value.
    /// - Parameter id: Tells it from other parts.
    public func part<Next>(id: some Hashable, get part: @escaping (Value) -> Next, set change: @escaping (inout Value, Next) -> Void) -> Binding<Next> {
        Binding<Next>(source.part(Identity(id)), get: { part(get()) }, set: { var v = get(); change(&v, $0); set(v) })
    }
    /// A part of the value, which is changed where it is.
    ///
    ///     TextField("City", text: $user[.city])
    public subscript<Next>(_ p: Part<Value, Next>) -> Binding<Next> { part(id: p.id, get: p.get, set: p.set) }
    #if !hasFeature(Embedded)
    /// The same for a property, as in `$user.name`. Embedded Swift 6.4 has no key paths.
    public subscript<Next>(dynamicMember path: WritableKeyPath<Value, Next>) -> Binding<Next> {
        part(id: path, get: { $0[keyPath: path] }, set: { $0[keyPath: path] = $1 })
    }
    #endif
}
/// Two that lead to the same value are the same. What the value is, those who read it depend on by themselves.
extension Binding: nonisolated Hashable {
    public nonisolated static func == (a: Binding, b: Binding) -> Bool { a.source == b.source }
    public nonisolated func hash(into h: inout Hasher) { h.combine(source) }
}
/// Where a binding leads to. What has a binding keeps the cell, so that no other can take its place in memory.
nonisolated struct Source: Hashable, Sendable {
    private let cell: ObjectIdentifier?, path: Identity
    private init(_ cell: ObjectIdentifier?, _ path: Identity) { self.cell = cell; self.path = path }
    init(_ cell: Cell<some Any>) { self.init(ObjectIdentifier(cell), .root) }
    func part(_ id: Identity) -> Source { Source(cell, path.adding(id.rawValue)) }
    /// One of its own, which `number` tells from all others.
    init(number: UInt64) { self.init(nil, Identity(rawValue: number)) }
}

public enum ColorScheme: Sendable { case light, dark }

/// What a view can know about where it is.
public struct EnvironmentValues {
    var isNarrowNow = false, hasKeyboardNow = false
    /// The language of the interface, which knows how to write numbers and dates.
    public internal(set) var locale = Locale()
    /// The day that it is here. It is made again at midnight.
    public internal(set) var today: Day?
    /// Whether dark or light ink is read.
    public internal(set) var colorScheme = ColorScheme.light
    /// The colours that go with what is around it: of texts, of lines, and of what is most important.
    public let theme: Theme
    /// Whether reading goes from right to left. Rows, columns and edges heed that by themselves.
    public let isMirrored: Bool
    let now: Daylight
    /// Whether the person wants things to fade instead of moving. What moves by itself heeds that by itself.
    public let prefersLessMotion: Bool
    /// The sky over this place, now. Who reads it is made again when the sun has moved.
    public var daylight: Daylight { Scope.note(Sky()); return now }
    private struct Sky: Readable { func read(in ui: inout UI) { _ = ui.daylight } }
    /// Whether there is room for only one thing at a time.
    public var isNarrow: Bool { Scope.note(Narrowness()); return isNarrowNow }
    private struct Narrowness: Readable { func read(in ui: inout UI) { _ = ui.isNarrow } }
    /// Whether a keyboard on the screen covers a part of it. What a person doesn't need while writing can give its room away.
    public var hasKeyboard: Bool { Scope.note(Typing()); return hasKeyboardNow }
    private struct Typing: Readable { func read(in ui: inout UI) { _ = ui.hasKeyboard } }
}
/// Reads one of the ``EnvironmentValues``.
///
///     @Environment(\.isNarrow) private var isNarrow
@propertyWrapper public struct Environment<Value> {
    private let look: (EnvironmentValues) -> Value
    public init(_ look: @escaping (EnvironmentValues) -> Value) { self.look = look }
    public var wrappedValue: Value { look(Scope.values) }
}
/// Two in the same place of a view read the same value.
extension Environment: nonisolated Hashable {
    public nonisolated static func == (a: Environment, b: Environment) -> Bool { true }
    public nonisolated func hash(into h: inout Hasher) {}
}
