// LoomViews/Keeping.swift
// Changes that wait, and values that stay.

import Loom
import LoomFlow

/// Changes to something that aren't made yet: what a form does before somebody presses Save.
///
///     @State private var draft: Draft<Profile>
///     TextField("Name", text: draft.binding.name)
///     Button("Save") { draft.apply() }.disabled(!draft.isChanged)
///
/// As long as nothing was changed, it is what the original is. Its own steps are undone one by one. Applying it is one step for everybody else.
public final class Draft<Value: Equatable> {
    private let original: Binding<Value>
    @Shared private var own: Value?
    private var past: [Value] = [], future: [Value] = []

    public init(_ original: Binding<Value>) { self.original = original; _own = Shared(wrappedValue: nil) }
    nonisolated deinit {}

    public var value: Value { own ?? original.wrappedValue }
    public var isChanged: Bool { own.map { $0 != original.wrappedValue } ?? false }
    /// For what changes it.
    public var binding: Binding<Value> { Binding(get: { self.value }, set: { self.change(to: $0) }) }
    private func change(to v: Value) {
        let now = value
        if v == now { return }
        past.append(now); future = []
        own = v
    }
    public var canUndo: Bool { _ = own; return !past.isEmpty }
    public var canRedo: Bool { _ = own; return !future.isEmpty }
    public func undo() { if let v = past.popLast() { future.append(value); own = v } }
    public func redo() { if let v = future.popLast() { past.append(value); own = v } }
    /// Makes the changes.
    public func apply() { if let own { original.wrappedValue = own }; forget() }
    /// Goes back to the original.
    public func discard() { forget() }
    private func forget() { past = []; future = []; own = nil }
}

// MARK: - Values that stay

/// A value that can be written down.
public protocol Storable: Equatable {
    init?(stored: String)
    var stored: String { get }
}
extension String: Storable { public init?(stored: String) { self = stored }; public var stored: String { self } }
extension Bool: Storable { public init?(stored: String) { self = stored == "true" || stored == "1" }; public var stored: String { self ? "true" : "false" } }
extension Int: Storable { public init?(stored: String) { self.init(stored) }; public var stored: String { "\(self)" } }
extension Double: Storable { public init?(stored: String) { self.init(stored) }; public var stored: String { "\(self)" } }
extension Storable where Self: RawRepresentable, RawValue: Storable {
    public init?(stored: String) { guard let r = RawValue(stored: stored) else { return nil }; self.init(rawValue: r) }
    public var stored: String { rawValue.stored }
}

/// Where values are that stay. On Apple's systems, `Program.run` sets it to the user's defaults. In tests, it is only a dictionary.
public final class Storage {
    public static let shared = Storage()
    private var known: [String: String] = [:], cells: [String: AnyObject] = [:]
    public var read: (String) -> String? = { _ in nil }, write: (String, String) -> Void = { _, _ in }
    /// One cell for each name, so that a view hears only of the values that it reads.
    fileprivate func cell<Value: Storable>(_ name: String, _ initial: Value) -> Cell<Value> {
        if let c = cells[name] as? Cell<Value> { return c }
        let c = Cell((read(name) ?? known[name]).flatMap { Value(stored: $0) } ?? initial)
        cells[name] = c
        return c
    }
    fileprivate func keep(_ name: String, _ text: String) { known[name] = text; write(name, text) }
    /// Forgets what it has in memory, as if the program were started again.
    package func restart() { cells = [:] }
}

/// A value that is still there when the program is started again.
///
///     @Stored("showsHidden") private var showsHidden = false
///
/// Everybody who asks for the same name has the same value.
@propertyWrapper public struct Stored<Value: Storable> {
    let name: String, initial: Value
    public init(wrappedValue: Value, _ name: String) { self.name = name; initial = wrappedValue }
    private var cell: Cell<Value> { Storage.shared.cell(name, initial) }
    public var wrappedValue: Value {
        get { cell.note(); return cell.value }
        nonmutating set { cell.write(newValue); Storage.shared.keep(name, newValue.stored) }
    }
    public var projectedValue: Binding<Value> { Binding(get: { wrappedValue }, set: { wrappedValue = $0 }) }
}
extension Stored: Hashable {
    public nonisolated static func == (a: Stored, b: Stored) -> Bool { a.name == b.name }
    public nonisolated func hash(into h: inout Hasher) { h.combine(name) }
}
