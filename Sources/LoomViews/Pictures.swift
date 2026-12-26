// LoomViews/Pictures.swift
// Photos, symbols, shapes and drawings.

public import Loom
import LoomLayout
public import LoomLight

/// A photo or a symbol, as large as it is, or smaller where there is less room.
public struct Image: Primitive {
    private enum Source { case photo(Photo), picture(Picture), symbol(Symbol) }
    private let source: Source, label: String
    private var fit: Fit?
    /// - Parameter label: What is on it, for those who can't see it. Without one, it is only there to look nice.
    public init(_ photo: Photo, label: String = "") { source = .photo(photo); self.label = label }
    public init(_ picture: Picture, label: String = "") { source = .picture(picture); self.label = label }
    /// A symbol. When it becomes another one, one goes out of focus and the other comes into it. See ``View/symbolStyle(_:)``.
    public init(_ symbol: Symbol, label: String = "") { source = .symbol(symbol); self.label = label }
    private func with(_ f: Fit) -> Image { var i = self; i.fit = f; return i }
    /// Takes all the room there is.
    public func resizable() -> Image { with(.stretch) }
    /// As large as there is room for, all of it.
    public func scaledToFit() -> Image { with(.fit) }
    /// Covers all the room there is. What doesn't fit is cut off.
    public func scaledToFill() -> Image { with(.fill) }

    public func _make(_ box: Box, _ ui: inout UI) {
        let s = fit == nil ? box.style : box.style.fills()
        switch source {
        case .photo(let p):
            let look = Scope.around.look
            ui.photo(p, fit ?? .fit, label: label, tint: look.tint, isMirrored: look.isMirrored, s)
        case .picture(let p): ui.picture(p, Scope.around.look.color, label: label, s)
        case .symbol(let v):
            let look = Scope.around.look
            ui.symbol(v, look.symbol.color(look.symbol.ink ?? look.color), label: label, s)
        }
    }
}
extension View {
    /// How symbols in it are drawn, and what they do: how large, how thick, whether they pulse or are drawn with a pen.
    public func symbolStyle(_ look: SymbolLook) -> some View { around { $0.look.symbol = look } }
    /// Multiplies the colours of photos in it with this one, as if they were seen through coloured glass. One in another goes through both.
    public func colorMultiply(_ color: Color) -> some View { around { $0.look.tint = $0.look.tint.multiplied(by: color) } }
    /// Shows photos in it as in a mirror. One in another is the right way round again.
    public func mirrored(_ isMirrored: Bool = true) -> some View { around { if isMirrored { $0.look.isMirrored.toggle() } } }
    /// Changes one thing about it.
    public func symbolEffect(_ e: SymbolEffect) -> some View { around { $0.look.symbol = $0.look.symbol.effect(e) } }
    public func symbolReaction(_ r: SymbolReaction, on value: some Hashable) -> some View { around { $0.look.symbol = $0.look.symbol.reaction(r, on: value) } }
}

/// A symbol with its name. The symbol is as large and as thick as the text wants it to be.
public struct Label: Primitive {
    let title: String, symbol: Symbol
    public init(_ title: String, symbol: Symbol) { self.title = title; self.symbol = symbol }
    public func _make(_ box: Box, _ ui: inout UI) {
        let look = Scope.around.look
        var s = box.holder.gap(7)
        s.box.arrangement = .row
        ui.container(s) { ui in
            ui.symbol(symbol, SymbolLook.beside(look.text).color(look.symbol.ink ?? look.color))
            Text(title).make(in: &ui)
        }
    }
}

/// The sky at a place and a time, with the sun in it.
///
///     ZStack { Sky(); content }
///
/// Without a time, it is that of now and here. Together with the appearance `adaptive`, everything on it is seen in its light.
public struct Sky: Primitive {
    private let daylight: Daylight?
    public init(_ daylight: Daylight? = nil) { self.daylight = daylight }
    public func _make(_ box: Box, _ ui: inout UI) {
        let d = daylight ?? ui.daylight
        ui.sky(d, box.style.fills())
    }
}
/// Many colours that run into each other: row by row, from the top left.
public struct MeshGradient: Primitive {
    private let mesh: ColorMesh
    public init(columns: Int, colors: [Color]) { mesh = ColorMesh(columns: columns, colors) }
    public func _make(_ box: Box, _ ui: inout UI) { ui.mesh(mesh, box.style.fills()) }
}

// MARK: - Shapes

/// A shape that takes all the room it is given. By itself, it has the colour of a text.
public protocol Shape: Primitive {
    func path(width: Float, height: Float) -> Path
    /// How round its corners are, if it is nothing but a box. The GPU draws those without a picture of them.
    var corners: Corners? { get }
}
/// Corners of a box.
public enum Corners: Sendable { case radius(Float), circle }
extension Shape {
    public var corners: Corners? { nil }
    public func _make(_ box: Box, _ ui: inout UI) { fill(Scope.around.look.color ?? ui.theme.text)._make(box, &ui) }
    public func fill(_ color: Color) -> Inked<Self> { Inked(shape: self, fill: color) }
    public func stroke(_ color: Color, lineWidth: Float = 1) -> Inked<Self> { Inked(shape: self, line: color, width: lineWidth) }
}
/// A shape in its colours.
public struct Inked<S: Shape>: Primitive {
    let shape: S
    var fill: Color?, line: Color?, width: Float = 1
    public func stroke(_ color: Color, lineWidth: Float = 1) -> Inked { var s = self; s.line = color; s.width = lineWidth; return s }
    public func _make(_ box: Box, _ ui: inout UI) {
        ui.apart(box) { ui in
            guard let corners = shape.corners else {
                return ui.drawing { d, _ in
                    let p = shape.path(width: d.width, height: d.height)
                    if let fill { d.fill(p, fill) }
                    if let line { d.stroke(p, line, width: width) }
                }
            }
            var s = switch corners { case .radius(let r): Style.fills().radius(r); case .circle: Style.fills().circle() }
            if let fill { s = s.fill(fill) }
            if let line { s = s.border(line, width) }
            ui.container(s) { _ in }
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
    public func _make(_ box: Box, _ ui: inout UI) {
        let around = Scope.around
        ui.apart(box) { $0.drawing(label: label) { d, ui in Scope.within(around) { Scope.reading(&ui) { draw(&d) } } } }
    }
}
