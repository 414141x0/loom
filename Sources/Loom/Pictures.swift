// Loom/Pictures.swift
// Photos, symbols and drawings.

public import FontGraphics
import LoomFoundation
import LoomLayout

public typealias Path = FontGraphics.Path
public typealias Point = Point2D
extension Path {
    /// A box from the corner.
    public init(width: Float, height: Float) { self.init(Rect2D(minX: 0, minY: 0, maxX: width, maxY: height)) }
    /// An ellipse that touches the sides of such a box.
    public init(ellipse width: Float, _ height: Float) {
        self.init()
        addEllipse(center: Point2D(x: width / 2, y: height / 2), rx: width / 2, ry: height / 2)
    }
}
/// A drawing that is sharp at any size, from an SVG. What it draws in `currentColor` has the colour of the texts around it.
public typealias Symbol = Picture

/// A picture made of pixels.
public final class Photo: Sendable {
    let bitmap: Bitmap
    public var width: Int { bitmap.width }
    public var height: Int { bitmap.height }
    /// - Parameter bitmap: Red, green, blue and opacity, with the colours multiplied by the opacity.
    public init(_ bitmap: Bitmap) { self.bitmap = bitmap }
    /// `nil` if it isn't a PNG.
    public convenience init?(png: [UInt8]) {
        do { self.init(try PNG.decode(png.span)) } catch { return nil }
    }
}

/// How a picture goes into a box with other proportions.
public enum Fit: UInt8, Sendable {
    /// All of it can be seen.
    case fit
    /// All of the box is covered.
    case fill
    case stretch
}

/// What a drawing is drawn on. Lengths are points, counted from the top left corner.
///
/// It is a list of what there is, so that a drawing that is the same as before isn't painted again.
public struct Drawing: Equatable {
    private enum Stroke: Equatable { case fill(Path, Color), line(Path, Color, StrokeStyle) }
    private var all: [Stroke] = []
    public let width: Float, height: Float
    init(width: Float, height: Float) { self.width = width; self.height = height }

    public mutating func fill(_ path: Path, _ color: Color) { all.append(.fill(path, color)) }
    public mutating func stroke(_ path: Path, _ color: Color, width: Float = 1, isRound: Bool = true, dashes: [Float] = []) {
        all.append(.line(path, color, StrokeStyle(width: width, cap: isRound ? .round : .butt, join: isRound ? .round : .miter, dashes: dashes)))
    }
    func paint(on c: inout Canvas, scale: Float) {
        for s in all {
            switch s {
            case .fill(let p, let color): c.fill(p, .nonZero, .color(color.components))
            case .line(let p, let color, let style): c.fill(p.stroked(style, scale: scale), .nonZero, .color(color.components))
            }
        }
    }
}

/// What an element shows instead of a text.
struct Art: Equatable {
    enum Kind: Equatable {
        case photo(Photo), symbol(Symbol, Color?), drawing(Drawing)
        static func == (a: Kind, b: Kind) -> Bool {
            switch (a, b) {
            case (.photo(let a), .photo(let b)): a === b
            case (.symbol(let a, let c), .symbol(let b, let d)): a === b && c == d
            case (.drawing(let a), .drawing(let b)): a == b
            default: false
            }
        }
    }
    var kind: Kind, fit: Fit
}

extension UI {
    /// A picture, as large as it is, or smaller where there is less room.
    /// - Parameter label: What is on it, for those who can't see it.
    public mutating func photo(
        _ photo: Photo, _ fit: Fit = .fit, label: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        art(Art(kind: .photo(photo), fit: fit), label, style, SIMD2(Float(photo.width), Float(photo.height)), line, column)
    }
    public mutating func symbol(
        _ symbol: Symbol, _ color: Color? = nil, label: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        art(Art(kind: .symbol(symbol, color), fit: .fit), label, style, SIMD2(symbol.width, symbol.height), line, column)
    }
    /// Something you draw. It is drawn again when it has another size, and when something it has read changes.
    public mutating func drawing(
        label: String = "", _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column, _ draw: @escaping (_ d: inout Drawing, _ ui: inout UI) -> Void
    ) {
        reader(label.isEmpty ? .none : .image, label, style, line, column) { ui, width, height in
            var d = Drawing(width: width, height: height)
            draw(&d, &ui)
            ui.art(Art(kind: .drawing(d), fit: .stretch), "", .fills(), .zero, #line, #column)
        }
    }

    private mutating func art(_ art: Art, _ label: String, _ style: Style, _ size: SIMD2<Float>, _ line: UInt32, _ column: UInt32) {
        let n = element(label.isEmpty ? .none : .image, line, column)
        var s = style
        if s.box.aspect == 0, art.fit != .stretch, size.y > 0 { s.box.aspect = size.x / size.y }
        apply(s, to: n)
        if !label.isEmpty { describe(n, label: label) }
        if tree.arts[n] != art { tree.arts[n] = art; tree.repaint(n) }
        if tree.boxes.wanted(n) != size.x { tree.boxes.setWidths(n, least: 0, natural: size.x) }
    }
}
