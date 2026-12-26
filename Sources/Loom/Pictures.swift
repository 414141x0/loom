// Loom/Pictures.swift
// Photos, symbols and drawings. All of them end up in an atlas, so that they are painted along with everything else.

import FontCore
import FontDrawing
public import FontGraphics
import LoomLayout

public typealias Path = FontGraphics.Path
public typealias Point = Point2D
extension Path {
    /// A box from the corner.
    public init(width: Float, height: Float) { self.init(Rect2D(minX: 0, minY: 0, maxX: width, maxY: height)) }
    /// An ellipse that touches the sides of such a box.
    public init(ellipse width: Float, _ height: Float) { self.init(); addEllipse(center: Point2D(x: width / 2, y: height / 2), rx: width / 2, ry: height / 2) }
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

    static func color(_ c: Color) -> RGBA { SIMD4(Float(c.bits & 255), Float(c.bits &>> 8 & 255), Float(c.bits &>> 16 & 255), Float(c.bits &>> 24)) / 255 }
    static func ink(_ c: Color) -> Paint { .color(color(c)) }
    public mutating func fill(_ path: Path, _ color: Color) { all.append(.fill(path, color)) }
    public mutating func stroke(_ path: Path, _ color: Color, width: Float = 1, isRound: Bool = true, dashes: [Float] = []) {
        all.append(.line(path, color, StrokeStyle(width: width, cap: isRound ? .round : .butt, join: isRound ? .round : .miter, dashes: dashes)))
    }
    func paint(on c: inout Canvas, scale: Float) {
        for s in all {
            switch s {
            case .fill(let p, let color): c.fill(p, .nonZero, Self.ink(color))
            case .line(let p, let color, let style): c.fill(p.stroked(style, scale: scale), .nonZero, Self.ink(color))
            }
        }
    }
}

/// What an element shows instead of a text.
struct Art {
    enum Kind { case photo(Photo), symbol(Symbol, Color?), drawing(Drawing) }
    var kind: Kind, fit: Fit
    /// Where a drawing is, and how large it was drawn, in pixels.
    var drawn: (handle: ImageAtlas.Handle, size: SIMD2<Int32>)?
}
/// A photo in one of its sizes. Each is smaller than the one before by the square root of 2.
struct PhotoSize: Hashable { var photo: ObjectIdentifier, step: Int }

extension UI {
    /// A picture, as large as it is, or smaller where there is less room.
    /// - Parameter label: What is on it, for those who can't see it.
    public mutating func photo(_ photo: Photo, _ fit: Fit = .fit, label: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column) {
        let n = art(.photo(photo), fit, label, style, SIMD2(Float(photo.width), Float(photo.height)), line, column)
        if case .photo(let old)? = arts.all[Int(nodes[Int(n)].art)]?.kind, old === photo, arts.all[Int(nodes[Int(n)].art)]?.fit == fit { return }
        arts.all[Int(nodes[Int(n)].art)] = Art(kind: .photo(photo), fit: fit)
        repaint(n)
    }
    public mutating func symbol(_ symbol: Symbol, _ color: Color? = nil, label: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column) {
        let n = art(.symbol(symbol, color), .fit, label, style, SIMD2(symbol.width, symbol.height), line, column)
        if case .symbol(let old, color)? = arts.all[Int(nodes[Int(n)].art)]?.kind, old === symbol { return }
        arts.all[Int(nodes[Int(n)].art)] = Art(kind: .symbol(symbol, color), fit: .fit)
        repaint(n)
    }
    /// Something you draw. It is drawn again when it has another size, and when something it has read changes.
    public mutating func drawing(label: String = "", _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column, _ draw: @escaping (_ d: inout Drawing, _ ui: inout UI) -> Void) {
        reader(label.isEmpty ? .none : .image, label, style, line, column) { ui, width, height in
            var d = Drawing(width: width, height: height)
            draw(&d, &ui)
            let n = ui.art(.drawing(d), .stretch, "", .fills(), .zero, 0, 5), a = Int(ui.nodes[Int(n)].art)
            if case .drawing(d)? = ui.arts.all[a]?.kind { return }
            ui.forget(ui.arts.all[a]?.drawn)
            ui.arts.all[a] = Art(kind: .drawing(d), fit: .stretch)
            ui.repaint(n)
        }
    }

    private mutating func art(_ kind: Art.Kind, _ fit: Fit, _ label: String, _ style: Style, _ size: SIMD2<Float>, _ line: UInt32, _ column: UInt32) -> Int32 {
        let n = element(label.isEmpty ? .none : .image, line, column)
        var s = style
        if s.box.aspect == 0, fit != .stretch, size.y > 0 { s.box.aspect = size.x / size.y }
        apply(s, to: n)
        if !label.isEmpty { describe(n, label: label) }
        if nodes[Int(n)].art < 0 { nodes[Int(n)].art = arts.add(Art(kind: kind, fit: fit)); repaint(n) }
        if boxes[n].natural.x < 0 || boxes.wanted(n) != size.x { boxes.setWidths(n, least: 0, natural: size.x) }
        return n
    }

    /// Makes room where a drawing was.
    mutating func forget(_ d: (handle: ImageAtlas.Handle, size: SIMD2<Int32>)?) { if let d { painter.photos.remove(d.handle) } }

    /// Adds a picture, as large as its box lets it be.
    mutating func paintArt(_ n: Int32, at p: SIMD2<Int32>, _ size: SIMD2<Int32>, space: Int) {
        guard size.x > 0, size.y > 0, let a = arts.all[Int(nodes[Int(n)].art)] else { return }
        switch a.kind {
        case .symbol(let s, let color):
            let ink = color ?? inks(n).text
            guard let v = painter.cache.sprite(s, in: Rect2D(minX: Float(p.x), minY: Float(p.y), maxX: Float(p.x &+ size.x), maxY: Float(p.y &+ size.y)), color: Drawing.color(ink)) else { return }
            add(v, ink, space: space)
        case .photo(let photo):
            let whole = SIMD2(Float(photo.width), Float(photo.height)), box = SIMD2<Float>(size), k = box / whole
            guard all(whole .> 0) else { return }
            let wanted = a.fit == .stretch ? box : whole * (a.fit == .fit ? k.min() : k.max())
            // The smallest that is large enough. The GPU does the rest.
            var step = 0, now = whole
            while all(now / 1.414_213_5 .>= wanted) || any(now .> 2046) { now /= 1.414_213_5; step += 1 }
            let made = SIMD2(max(Int(now.x), 1), max(Int(now.y), 1)), key = PhotoSize(photo: ObjectIdentifier(photo), step: step)
            var place = painter.photoSizes[key].flatMap { painter.photos.place(of: $0) }
            if place == nil {
                let small = step == 0 ? photo.bitmap : photo.bitmap.resampled(width: made.x, height: made.y, from: Rect2D(minX: 0, minY: 0, maxX: whole.x, maxY: whole.y))
                guard let h = painter.photos.insert(width: made.x, height: made.y, pixels: small.pixels) else { painter.isFull = true; return }
                painter.photoSizes[key] = h
                place = painter.photos.place(of: h)
            }
            guard let at = place else { return }
            // What is seen of it, and where.
            let shown = pointwiseMin(wanted, box), part = shown / wanted, from = SIMD2<Float>(p) + (box - shown) / 2, r = SIMD2(Float(at.rect.width), Float(at.rect.height)), corner = SIMD2(Float(at.rect.x), Float(at.rect.y)) + r * (1 - part) / 2
            add(from, from + shown, page: at.page, SIMD4<UInt16>(SIMD4(corner.x, corner.y, r.x * part.x, r.y * part.y).rounded(.toNearestOrAwayFromZero)), space: space)
        case .drawing(let drawing):
            let size = pointwiseMin(size, SIMD2(2046, 2046))
            var place = a.drawn.flatMap { $0.size == size ? painter.photos.place(of: $0.handle) : nil }
            if place == nil {
                forget(a.drawn)
                var c = Canvas(PixelRect(x: 0, y: 0, width: Int(size.x), height: Int(size.y)), transform: .scale(sx: scale, sy: scale))
                drawing.paint(on: &c, scale: scale)
                guard let h = painter.photos.insert(width: Int(size.x), height: Int(size.y), pixels: c.bitmap().pixels) else { painter.isFull = true; return }
                arts.all[Int(nodes[Int(n)].art)]?.drawn = (h, size)
                place = painter.photos.place(of: h)
            }
            guard let at = place else { return }
            add(SIMD2<Float>(p), SIMD2<Float>(p &+ size), page: at.page, SIMD4(UInt16(at.rect.x), UInt16(at.rect.y), UInt16(at.rect.width), UInt16(at.rect.height)), space: space)
        }
    }
    private mutating func add(_ from: SIMD2<Float>, _ to: SIMD2<Float>, page: Int, _ source: SIMD4<UInt16>, space: Int) {
        let q = SIMD4(from.x, from.y, to.x, to.y) * 4
        painter.next.append(Instance(.picture, SIMD4<Int16>(clamping: SIMD4<Int32>(q.rounded(.toNearestOrAwayFromZero))), .white, space: space, source: source, detail: UInt8(Painter.glyphPages &+ page)).record)
    }
}
