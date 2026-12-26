// LoomViews/Pictures.swift
// Photos, symbols, shapes and drawings.

public import Loom
import LoomLayout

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

    public func _make(_ box: Box, _ ui: inout UI) {
        let s = fit == nil ? box.style : box.style.fills()
        switch source {
        case .photo(let p): ui.photo(p, fit ?? .fit, label: label, s)
        case .symbol(let p): ui.symbol(p, Scope.around.look.color, label: label, s)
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
