// LoomViews/Drawing.swift
// Pictures, shapes, and views that depend on how much room there is.

public import Loom
import LoomLayout

// MARK: - Pictures

/// A photo or a symbol, as large as it is, or smaller where there is less room.
public struct Image: Primitive {
    private enum Source { case photo(Photo), symbol(Symbol) }
    private let source: Source, label: String
    private var fit: Fit?
    /// - Parameter label: What is on it, for those who can't see it. Without one, it is only there to look nice.
    public init(_ photo: Photo, label: String = "") { source = .photo(photo); self.label = label }
    public init(_ symbol: Symbol, label: String = "") { source = .symbol(symbol); self.label = label }
    private func with(_ f: Fit) -> Image { var i = self; i.fit = f; return i }
    /// Takes all the room there is.
    public func resizable() -> Image { with(.stretch) }
    /// As large as there is room for, all of it.
    public func scaledToFit() -> Image { with(.fit) }
    /// Covers all the room there is. What doesn't fit is cut off.
    public func scaledToFill() -> Image { with(.fill) }

    public static func _make(_ view: Image, _ box: Box, _ ui: inout UI) {
        let s = view.fit == nil ? box.style : box.style.fills()
        switch view.source {
        case .photo(let p): ui.photo(p, view.fit ?? .fit, label: view.label, s, line: 1, column: 30)
        case .symbol(let p): ui.symbol(p, Scope.around.look.color, label: view.label, s, line: 1, column: 31)
        }
    }
}
/// A symbol with its name.
public struct Label: View {
    let title: String, symbol: Symbol
    public init(_ title: String, symbol: Symbol) { self.title = title; self.symbol = symbol }
    public var body: some View { HStack(spacing: 6) { Image(symbol).scaledToFit().frame(width: 16, height: 16); Text(title) } }
}

// MARK: - Shapes

/// A shape that takes all the room it is given. By itself, it has the colour of a text.
public protocol Shape: Primitive {
    func path(width: Float, height: Float) -> Path
    /// How round its corners are, if it is nothing but a box. The GPU draws those without a picture of them.
    var corners: Corners? { get }
}
public enum Corners: Sendable { case radius(Float), circle }
extension Shape {
    public var corners: Corners? { nil }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) { Inked<Self>._make(view.fill(Scope.around.look.color ?? ui.theme.text), box, &ui) }
    public func fill(_ color: Color) -> Inked<Self> { Inked(shape: self, fill: color) }
    public func stroke(_ color: Color, lineWidth: Float = 1) -> Inked<Self> { Inked(shape: self, line: color, width: lineWidth) }
}
public struct Inked<S: Shape>: Primitive {
    let shape: S
    var fill: Color?, line: Color?, width: Float = 1
    public func stroke(_ color: Color, lineWidth: Float = 1) -> Inked { var s = self; s.line = color; s.width = lineWidth; return s }
    public static func _make(_ view: Inked, _ box: Box, _ ui: inout UI) {
        apart(box, &ui) { ui in
            guard let c = view.shape.corners else {
                return ui.drawing(line: 1, column: 32) { d, _ in
                    let p = view.shape.path(width: d.width, height: d.height)
                    if let c = view.fill { d.fill(p, c) }
                    if let c = view.line { d.stroke(p, c, width: view.width) }
                }
            }
            var s = Style.fills()
            if case .radius(let r) = c { s = s.radius(r) } else { s = s.circle() }
            if let c = view.fill { s = s.fill(c) }
            if let c = view.line { s = s.border(c, view.width) }
            ui.column(s, line: 1, column: 33) { _ in }
        }
    }
}
public struct Rectangle: Shape {
    public init() {}
    public var corners: Corners? { .radius(0) }
    public func path(width: Float, height: Float) -> Path { Path(width: width, height: height) }
}
public struct RoundedRectangle: Shape {
    let radius: Float
    public init(cornerRadius: Float) { radius = cornerRadius }
    public var corners: Corners? { .radius(radius) }
    public func path(width: Float, height: Float) -> Path { Path(width: width, height: height) }
}
public struct Capsule: Shape {
    public init() {}
    public var corners: Corners? { .radius(1e4) }
    public func path(width: Float, height: Float) -> Path { Path(width: width, height: height) }
}
public struct Circle: Shape {
    public init() {}
    public var corners: Corners? { .circle }
    public func path(width: Float, height: Float) -> Path { Path(ellipse: min(width, height), min(width, height)) }
}
public struct Ellipse: Shape {
    public init() {}
    public func path(width: Float, height: Float) -> Path { Path(ellipse: width, height) }
}

/// Something you draw. It is drawn again when what it has read or its size is another.
public struct Canvas: Primitive {
    let label: String, draw: (inout Drawing) -> Void
    public init(label: String = "", _ draw: @escaping (inout Drawing) -> Void) { self.label = label; self.draw = draw }
    public static func _make(_ view: Canvas, _ box: Box, _ ui: inout UI) {
        apart(box, &ui) { ui in ui.drawing(label: view.label, line: 1, column: 34) { d, ui in d = Scope.reading(&ui) { [now = d] in var d = now; view.draw(&d); return d } } }
    }
}

// MARK: - Room

/// Shows the first view in it that fits, or else the last.
///
/// All of them are there, and which one is shown is decided where the widths are: nothing is made again when the window gets narrower.
public struct ViewThatFits<Content: View>: Primitive {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        var s = box.holder
        s.box.arrangement = .first
        ui.container(.none, s, "", 1, 35) { Content._make(view.content, Box(), &$0) }
    }
}

public struct GeometryProxy: Equatable, Sendable { public let width: Float, height: Float }
/// Makes a view for the room there is. It is made again when that is another, so prefer `ViewThatFits`, `Flow` and `Grid`, which aren't.
public struct GeometryReader<Content: View>: Primitive {
    let content: (GeometryProxy) -> Content
    public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) { self.content = content }
    public static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        let around = Scope.around
        apart(box, &ui) { ui in
            ui.reader(line: 1, column: 36) { ui, width, height in
                Scope.within(around) { let v = Scope.reading(&ui) { view.content(GeometryProxy(width: width, height: height)) }; Content._make(v, Box(), &ui) }
            }
        }
    }
}

/// Two views in the same place, of which one says how large both are.
struct Laid<Content: View, Extra: View>: Primitive {
    let content: Content, extra: Extra, alignment: Alignment, isOver: Bool
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        var s = box.holder, e = Style.fills()
        s.box.arrangement = .stack
        e.box.arrangement = .stack; e.box.justify = view.alignment.x; e.box.align = view.alignment.y
        e.box.isExtra = true; e.isWrapper = true
        ui.container(.none, s, "", 1, 37) { ui in
            if view.isOver { Content._make(view.content, Box(), &ui) }
            ui.container(.none, e, "", 1, 38) { Extra._make(view.extra, Box(), &$0) }
            if !view.isOver { Content._make(view.content, Box(), &ui) }
        }
    }
}

/// Does something when a value is another than the last time.
struct Watched<Content: View, Value: Equatable>: Primitive {
    final class Last { var value: Value; init(_ v: Value) { value = v }; nonisolated deinit {} }
    let content: Content, value: Value, action: (Value, Value) -> Void
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        ui.container(.none, box.holder, "", 1, 39) { ui in
            let last = ui.state(Last(view.value), line: 0, column: 1).value, old = last.value
            if old != view.value { last.value = view.value; view.action(old, view.value) }
            Content._make(view.content, Box(), &ui)
        }
    }
}
struct Dragged<Content: View>: Primitive {
    let content: Content, action: (Drag) -> Void
    static func _make(_ view: Self, _ box: Box, _ ui: inout UI) {
        ui.container(.none, box.holder, "", 1, 40) { ui in ui.onDrag { d, e in Scope.act(&e) { view.action(d) } }; Content._make(view.content, Box(), &ui) }
    }
}

extension View {
    /// Something in front of it, which has the room that it has.
    public func overlay(alignment: Alignment = .center, @ViewBuilder _ content: () -> some View) -> some View { Laid(content: self, extra: content(), alignment: alignment, isOver: true) }
    /// Something behind it, which has the room that it has.
    public func background(alignment: Alignment = .center, @ViewBuilder _ content: () -> some View) -> some View { Laid(content: self, extra: content(), alignment: alignment, isOver: false) }
    /// Does something when a value is another than before. What it changes is seen in the next frame.
    public func onChange<V: Equatable>(of value: V, _ action: @escaping (_ old: V, _ new: V) -> Void) -> some View { Watched(content: self, value: value, action: action) }
    /// Follows a finger or a pressed pointer.
    public func onDrag(_ action: @escaping (Drag) -> Void) -> some View { Dragged(content: self, action: action) }
}

// MARK: - Forms

/// Something with what it is called.
public struct LabeledContent<Content: View>: View {
    let title: String, content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View { HStack { Text(title); Spacer(minLength: 8); content } }
}
extension LabeledContent where Content == Text { public init(_ title: String, value: String) { self.init(title) { Text(value).secondary() } } }

/// Something that can be opened to see more.
public struct DisclosureGroup<Content: View>: View {
    @State private var isOpen = false
    let title: String, content: Content
    public init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button((isOpen ? "▾ " : "▸ ") + title) { isOpen.toggle() }.buttonStyle(.borderless)
            if isOpen { content.padding(.leading, 18) }
        }
    }
}
/// Sections one below the other.
public struct Form<Content: View>: View {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View { ScrollView { VStack(spacing: 18) { content }.padding() } }
}
