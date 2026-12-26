// LoomViews/View.swift
// Views: values that say what an interface looks like.

public import Loom

/// Something to see, made of other views.
///
///     struct Counter: View {
///         @State private var count = 0
///         var body: some View {
///             HStack {
///                 Text("\(count)").font(.title)
///                 Button("Add") { count += 1 }
///             }
///             .padding()
///             .glass()
///         }
///     }
///
/// A view is made again when something its body has read changes, and only then. Say that it is `Hashable` if its properties are, and it isn't
/// either when what is around it is made again and it is the same as before. `@State` and bindings are.
public protocol View {
    associatedtype Body: View
    @ViewBuilder var body: Body { get }
    /// Makes the elements. Only views that aren't made of others have their own.
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI)
}

extension View {
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { ui.part(box.holder, line: 1, column: 1, composed(view) { Scope.bind(view, &$0) }) }
}
extension View where Self: Hashable {
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        ui.part(box.holder, input: Input(view: view, look: Scope.around.look), line: 1, column: 1, composed(view) { Scope.bind(hashing: view, &$0) })
    }
}
private struct Input<V: Hashable>: Hashable { var view: V, look: Around.Look }
private func composed<V: View>(_ view: V, _ bind: @escaping (inout UI) -> Void) -> (inout UI) -> Void {
    let around = Scope.around
    return { ui in
        bind(&ui)
        Scope.within(around) {
            let body = Scope.reading(&ui) { view.body }
            V.Body._make(body, Box(), &ui)
        }
    }
}

extension UI {
    /// Shows views in all the room there is.
    ///
    ///     var ui = UI(fonts: fonts) { ui in ui.show { ContentView() } }
    @MainActor public mutating func show(@ViewBuilder _ views: () -> some View) {
        stack(.fills(), line: 1, column: 25) { ui in
            let v = Scope.reading(&ui, views)
            AnyView(v).make(Box(), &ui)
        }
    }
}

/// A view that isn't made of others.
public protocol Primitive: View where Body == Never {}
extension Primitive { public var body: Never { fatalError("It has no body") } }
extension Never: Primitive {
    public typealias Body = Never
    public static func _make(_ view: Never, _ box: Box, _ ui: inout UI) {}
}

/// What modifiers around a view want from its element. As long as they fit into one element, there is only one.
public struct Box {
    var style = Style.plain
    var hasPadding = false, hasGlass = false, hasFill = false, hasOpacity = false, hasMotion = false, hasShift = false
    /// Whether something was asked for that is inside of where the element is, how it moves and how clear it is.
    var isOpen: Bool { !(hasPadding || hasGlass || hasFill) }
    var isEmpty: Bool { isOpen && !(hasOpacity || hasMotion || hasShift) }
    init() {}

    /// For an element that only holds others.
    var holder: Style {
        var s = style
        s.box.align = .center
        s.hugs = true
        // Glass in it is on the level of what is around it, unless it has a level of its own.
        s.isWrapper = !hasGlass && !hasFill
        return s
    }
}

/// Makes a view in an element of its own if something is wanted from it that it can't do.
func apart(_ box: Box, _ ui: inout UI, _ body: (inout UI) -> Void) {
    if box.isEmpty { return body(&ui) }
    ui.container(.none, box.holder, "", 2, 1, body)
}

// MARK: - Building

public struct EmptyView: Primitive {
    public init() {}
    public static func _make(_ view: EmptyView, _ box: Box, _ ui: inout UI) {}
}

/// Several views, one after another. What is around them says where they go.
public struct Several<each V: View>: Primitive {
    let views: (repeat each V)
    init(_ views: repeat each V) { self.views = (repeat each views) }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        var i = 0
        func make<W: View>(_ w: W) { ui.at(i) { W._make(w, box, &$0) }; i += 1 }
        repeat make(each view.views)
    }
}
/// One of two views.
public enum Either<A: View, B: View>: Primitive {
    case first(A), second(B)
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        switch view {
        case .first(let v): ui.at(100) { A._make(v, box, &$0) }
        case .second(let v): ui.at(101) { B._make(v, box, &$0) }
        }
    }
}
extension Optional: View where Wrapped: View {
    public typealias Body = Never
    public var body: Never { fatalError("It has no body") }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { if let view { Wrapped._make(view, box, &ui) } }
}
/// A view of any kind.
public struct AnyView: Primitive {
    let make: (Box, inout UI) -> Void
    public init<V: View>(_ view: V) { make = { V._make(view, $0, &$1) } }
    public static func _make(_ view: AnyView, _ box: Box, _ ui: inout UI) { view.make(box, &ui) }
}

@resultBuilder public enum ViewBuilder {
    public static func buildExpression<V: View>(_ v: V) -> V { v }
    public static func buildBlock() -> EmptyView { EmptyView() }
    public static func buildBlock<V: View>(_ v: V) -> V { v }
    public static func buildBlock<each V: View>(_ v: repeat each V) -> Several<repeat each V> { Several(repeat each v) }
    public static func buildOptional<V: View>(_ v: V?) -> V? { v }
    public static func buildEither<A: View, B: View>(first: A) -> Either<A, B> { .first(first) }
    public static func buildEither<A: View, B: View>(second: B) -> Either<A, B> { .second(second) }
    public static func buildLimitedAvailability<V: View>(_ v: V) -> AnyView { AnyView(v) }
}
