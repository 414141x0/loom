// LoomViews/Scope.swift
// What is going on while views are made and used.

package import Loom
import LocaleKit
import LoomFlow
package import LoomFoundation
import LoomLight

/// What property wrappers have to know and can't be told: which view is asking, whether it is being made or used, and by which edit.
///
/// A body and an action run from beginning to end on the main actor, so that what is said here holds for all of it.
package enum Scope {
    static var around = Around()
    /// What a body has read so far, or `nil` if none is being read.
    private static var reads: [any Readable]?
    static var values = EnvironmentValues(theme: Theme(isLight: false), isMirrored: false, now: Daylight(sun: Sun(altitude: 30, azimuth: 200)), prefersLessMotion: false)
    private static var lastNumber: UInt64 = 0
    /// A number that is given only once.
    #if !hasFeature(Embedded)
    /// Tells types apart in a way that is the same each time the program runs, which costs more.
    package static var kind: ((Any.Type) -> Identity)?
    #endif
    static func nextNumber() -> UInt64 { lastNumber += 1; return lastNumber }

    // A task goes on after its view was made, and asks for the state of it then.
    #if !hasFeature(Embedded)
    /// Where the state is of the view that has begun what runs now.
    @TaskLocal static var store: Store?
    static func belonging<R>(to s: Store?, _ body: () -> R) -> R { $store.withValue(s, operation: body) }
    #else
    /// There are no values of tasks in Embedded Swift. A task finds the state that a body or an action has read.
    static var store: Store? { nil }
    static func belonging<R>(to s: Store?, _ body: () -> R) -> R { body() }
    #endif

    /// The edit of the action that runs now.
    private static var change: Change?
    private final class Change { var edit: Edit; init(_ e: consuming Edit) { edit = e } }

    static func within<R>(_ a: Around, _ body: () -> R) -> R {
        let outer = around
        around = a
        defer { around = outer }
        return body()
    }

    /// Looks at values. What is being made depends on them from now on.
    package static func reading<R>(_ ui: inout UI, _ body: () -> R) -> R {
        let outer = reads
        reads = []
        values = EnvironmentValues(isNarrowNow: ui.isNarrowNow, hasKeyboardNow: ui.hasKeyboardNow, locale: ui.locale, today: ui.today, colorScheme: ui.lighting.isDark ? .dark : .light, theme: ui.theme, isMirrored: ui.isMirrored, now: ui.currentDaylight.value, prefersLessMotion: ui.prefersLessMotion)
        let result = body()
        for r in reads ?? [] { r.read(in: &ui) }
        reads = outer
        return result
    }
    static func note(_ r: any Readable) { reads?.append(r) }

    /// An action of the view that is being made now. All that it writes is one step, which can be undone at once.
    static func action(_ body: @escaping () -> Void) -> Action {
        let around = around
        return { e in act(&e, around, body) }
    }
    static func action<Value>(_ body: @escaping (Value) -> Void) -> (Value, inout Edit) -> Void {
        let around = around
        return { v, e in act(&e, around) { body(v) } }
    }
    private static func act(_ e: inout Edit, _ around: Around, _ body: () -> Void) {
        let c = Change(Edit()), outer = change
        swap(&c.edit, &e)
        change = c
        belonging(to: around.store) { within(around, body) }
        change = outer
        swap(&c.edit, &e)
    }

    static func write<Value>(_ cell: Cell<Value>, _ v: Value) {
        if let change { change.edit[cell] = v; return }
        // Not in an action, such as when an answer has come from a server.
        var e = Edit()
        e[cell] = v
        e.commit()
    }
}

/// What views get from those around them.
struct Around {
    struct Look: Hashable {
        var text = TextLook.body, color: Color?, symbol = SymbolLook.symbol(16), button = UI.ButtonKind.plain
        var showsTitles = true
        /// Room at the end of what scrolls, for what floats over it.
        var room: Float = 0
        /// Around each row of a list.
        var insets = SIMD2<Float>(14, 6)
        /// Whether texts in lists can be chosen.
        var isSelectable = false
        /// What the colours of photos are multiplied with, and whether they are seen as in a mirror.
        var tint = Color.white, isMirrored = false
        /// What is to be written in fields.
        var traits = FieldTraits()
    }
    var look = Look()
    var key: KeyChord?
    /// What to do about links.
    var openLink: ((String) -> Void)?
    /// Shows another page.
    var push: ((Page) -> Void)?
    /// Whether it is in a menu, and what closes that.
    var isInMenu = false
    var done: (() -> Void)?
    /// Where the state of the view is whose body this is.
    var store: Store?
}

/// The state of a view, for as long as it is there.
package final class Store {
    private var known: [(place: Identity, cell: AnyObject)] = []
    package var cells: [AnyObject] { known.map { $0.cell } }
    /// Is given each new cell.
    package var recall: ((AnyObject) -> Void)?
    /// The value that is declared at a place.
    func cell<Value>(at place: Identity, _ make: () -> Cell<Value>) -> Cell<Value> {
        for c in known where c.place == place { if let cell = c.cell as? Cell<Value> { return cell } }
        let new = make()
        known.append((place, new))
        recall?(new)
        return new
    }
}

/// Something a body can depend on.
protocol Readable { func read(in ui: inout UI) }
extension Cell: Readable { func read(in ui: inout UI) { _ = ui[self] } }
