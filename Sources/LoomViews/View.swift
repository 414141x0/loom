// LoomViews/View.swift
// Views: values that say what an interface looks like.

public import Loom
import LoomFoundation
import LoomLayout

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
/// A view is made again when something its body has read changes, and only then. Say that it is `Hashable` if its properties are, and it
/// isn't either when what is around it is made again and it is the same as before. `@State` and bindings are.
public protocol View {
    associatedtype Body: View
    @ViewBuilder var body: Body { get }
    /// Makes the elements. Only views that aren't made of others have their own.
    func _make(_ box: Box, _ ui: inout UI)
}

extension View {
    public func _make(_ box: Box, _ ui: inout UI) { ui.part(box.holder, part) }
}
extension View where Self: Hashable {
    public func _make(_ box: Box, _ ui: inout UI) { ui.part(box.holder, input: Input(view: self, look: Scope.around.look), part) }
}
private struct Input<V: Hashable>: Hashable { var view: V, look: Around.Look }

extension View {
    /// The view as a part of an interface, which runs by itself when something changes.
    fileprivate var part: (inout UI) -> Void {
        let around = Scope.around
        return { ui in
            var own = around
            own.store = ui.kept { Store() }
            Scope.within(own) { ui.make { body } }
        }
    }
    /// Makes the view with nothing wanted from its element.
    func make(in ui: inout UI) { _make(Box(), &ui) }
}

extension UI {
    /// Makes views where the next element goes. What is being made depends on what `views` reads.
    mutating func make(_ box: Box = Box(), _ views: () -> some View) {
        let v = Scope.reading(&self, views)
        v._make(box, &self)
    }
    /// Shows views in all the room there is.
    ///
    ///     var ui = UI(fonts: fonts) { ui in ui.show { ContentView() } }
    public mutating func show(@ViewBuilder _ views: () -> some View) {
        stack(.fills()) { $0.make(Box(), views) }
    }
}

/// A view that isn't made of others.
public protocol Primitive: View where Body == Never {}
extension Primitive {
    public var body: Never { fatalError("It has no body") }
}
extension Never: Primitive {
    public typealias Body = Never
    public func _make(_ box: Box, _ ui: inout UI) {}
}

/// What modifiers around a view want from its element. As long as they fit into one element, there is only one.
public struct Box {
    /// What an element has at most one of.
    struct Layers: OptionSet {
        let rawValue: UInt16
        static let padding = Layers(rawValue: 1)
        /// Glass, a colour or a border.
        static let surface = Layers(rawValue: 2)
        static let opacity = Layers(rawValue: 4), motion = Layers(rawValue: 8), shift = Layers(rawValue: 16)
        static let scale = Layers(rawValue: 32), turn = Layers(rawValue: 64), transition = Layers(rawValue: 128), match = Layers(rawValue: 256), reaction = Layers(rawValue: 512)
    }
    package var style = Style.plain
    var layers: Layers = []
    init() {}

    /// For an element that only holds others.
    var holder: Style {
        var s = style
        s.box.align = .center
        s.hugs = true
        // Glass in it is on the level of what is around it, unless it has a level of its own.
        s.isWrapper = !layers.contains(.surface)
        return s
    }
}

extension UI {
    /// Makes something in an element of its own if something is wanted from it that it can't do.
    package mutating func apart(_ box: Box, _ body: (inout UI) -> Void) {
        if box.layers.isEmpty { body(&self) } else { container(box.holder) { body(&$0) } }
    }
}

// MARK: - Building

public struct EmptyView: Primitive {
    public init() {}
    public func _make(_ box: Box, _ ui: inout UI) {}
}

/// Two views, one after the other. What is around them says where they go. More than two are pairs in pairs.
public struct Pair<First: View, Second: View>: Primitive {
    let first: First, second: Second
    public func _make(_ box: Box, _ ui: inout UI) {
        ui.with(Identity(rawValue: 1)) { first._make(box, &$0) }
        ui.with(Identity(rawValue: 2)) { second._make(box, &$0) }
    }
}
/// One of two views.
public enum Either<A: View, B: View>: Primitive {
    case first(A), second(B)
    public func _make(_ box: Box, _ ui: inout UI) {
        switch self {
        case .first(let v): ui.with(Identity(rawValue: 100)) { v._make(box, &$0) }
        case .second(let v): ui.with(Identity(rawValue: 101)) { v._make(box, &$0) }
        }
    }
}
extension Optional: View where Wrapped: View {
    public var body: Never { fatalError("It has no body") }
    public func _make(_ box: Box, _ ui: inout UI) { self?._make(box, &ui) }
}
/// A view of any kind.
public struct AnyView: Primitive {
    private let make: (Box, inout UI) -> Void
    public init<V: View>(_ view: V) {
        #if hasFeature(Embedded)
        let kind = Identity(ObjectIdentifier(V.self))
        #else
        let kind = Scope.kind?(V.self) ?? Identity(ObjectIdentifier(V.self))
        #endif
        make = { box, ui in ui.with(kind) { view._make(box, &$0) } }
    }
    public func _make(_ box: Box, _ ui: inout UI) { make(box, &ui) }
}

@resultBuilder public enum ViewBuilder {
    public static func buildExpression<V: View>(_ v: V) -> V { v }
    public static func buildBlock() -> EmptyView { EmptyView() }
    // Not a parameter pack: Embedded Swift 6.4 can't go through one and call what a protocol asks for.
    public static func buildPartialBlock<V: View>(first: V) -> V { first }
    public static func buildPartialBlock<A: View, B: View>(accumulated: A, next: B) -> Pair<A, B> { Pair(first: accumulated, second: next) }
    public static func buildOptional<V: View>(_ v: V?) -> V? { v }
    public static func buildEither<A: View, B: View>(first: A) -> Either<A, B> { .first(first) }
    public static func buildEither<A: View, B: View>(second: B) -> Either<A, B> { .second(second) }
    public static func buildLimitedAvailability<V: View>(_ v: V) -> AnyView { AnyView(v) }
}
