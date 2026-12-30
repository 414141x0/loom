// Loom/Pictures.swift
// Photos, symbols and drawings.

public import CurveKit
import Film
import FontDrawing
public import FontGraphics
import ImageCodecs
import LoomFoundation
import LoomLayout
public import LoomLight
public import VectorSymbols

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
public typealias Picture = FontGraphics.Picture
public typealias Symbol = VectorSymbols.Symbol

extension Bitmap {
    /// - Parameter orientation: How the camera was held, as EXIF counts it, from 1 to 8.
    func upright(_ orientation: Int) -> Bitmap {
        guard 2...8 ~= orientation else { return self }
        let isTurned = orientation > 4, w = isTurned ? height : width, h = isTurned ? width : height
        var out = [UInt8](repeating: 0, count: pixels.count), to = out.mutableSpan
        let from = pixels.span, mirrorsX = [2, 3, 7, 8].contains(orientation), mirrorsY = [3, 4, 6, 7].contains(orientation)
        for y in 0..<h {
            for x in 0..<w {
                var a = isTurned ? y : x, b = isTurned ? x : y
                if mirrorsX { a = width &- 1 &- a }
                if mirrorsY { b = height &- 1 &- b }
                for k in 0..<4 { to[(y &* w &+ x) &* 4 &+ k] = from[(b &* width &+ a) &* 4 &+ k] }
            }
        }
        return Bitmap(width: w, height: h, pixels: out)
    }
}
extension Bitmap {
    /// Pixels of a photo from a phone, with the colours multiplied by the opacity.
    init(_ s: Still, _ pixels: [UInt8]) {
        self.init(width: s.width, height: s.height, pixels: pixels)
        guard s.hasAlpha else { return }
        for i in 0..<pixels.count / 4 { let a = Int(pixels[i * 4 + 3]); if a < 255 { for k in i * 4..<i * 4 + 3 { self.pixels[k] = UInt8((Int(pixels[k]) * a + 127) / 255) } } }
    }
}
/// A picture made of pixels.
public final class Photo: Sendable {
    let bitmap: Bitmap
    public var width: Int { bitmap.width }
    public var height: Int { bitmap.height }
    /// - Parameter bitmap: Red, green, blue and opacity, with the colours multiplied by the opacity.
    public init(_ bitmap: Bitmap) { self.bitmap = bitmap }
    /// The first picture of a file, upright. `nil` if it is none of PNG, JPEG, HEIC, WebP, TIFF, GIF, BMP and some older ones, or damaged.
    @export(interface)
    public convenience init?(data: [UInt8]) {
        do {
            if Still.canRead(data.span) { let s = try Still(data); self.init(Bitmap(s, try s.pixels())); return }
            let file = try ImageFile(data)
            self.init(try file.pixels().bitmap.upright(file.infos[0].orientation))
        } catch { return nil }
    }
    /// The same, away from the interface and on as many cores as help. Large photos are there several times as soon.
    @export(interface)
    @concurrent public static func decoded(_ data: [UInt8]) async -> Photo? {
        do {
            if Still.canRead(data.span) { let s = try Still(data); return Photo(Bitmap(s, try await s.concurrentPixels())) }
            let file = try ImageFile(data)
            return Photo(try await file.pixels(concurrentlyAt: 0).bitmap.upright(file.infos[0].orientation))
        } catch { return nil }
    }
}

extension Path {
    /// The way of a curve.
    public init(_ curve: Curve<SIMD2<Float>>) {
        self.init()
        let c = curve.cubic(tolerance: 0.01)
        func point(_ p: SIMD2<Float>) -> Point { Point(x: p.x, y: p.y) }
        for i in 0..<c.count {
            let p = c.span(i).points
            if i == 0 || c.span(i - 1).points[3] != p[0] { moveTo(point(p[0])) }
            cubicTo(c1: point(p[1]), c2: point(p[2]), to: point(p[3]))
        }
        if c.isClosed { close() }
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
    /// A line from point to point.
    public mutating func line(_ points: [SIMD2<Float>], _ color: Color, width: Float = 1, isRound: Bool = true, dashes: [Float] = []) {
        stroke(Self.path(points), color, width: width, isRound: isRound, dashes: dashes)
    }
    /// A curve, with as many lines as it needs to look round at any size.
    public mutating func curve(_ c: Curve<SIMD2<Float>>, _ color: Color, width: Float = 1, isRound: Bool = true, dashes: [Float] = []) {
        stroke(Path(c), color, width: width, isRound: isRound, dashes: dashes)
    }
    /// What is between some points.
    public mutating func polygon(_ points: [SIMD2<Float>], _ color: Color) { var p = Self.path(points); p.close(); fill(p, color) }
    public mutating func dot(_ at: SIMD2<Float>, radius: Float, _ color: Color) {
        var p = Path()
        p.addEllipse(center: Point(x: at.x, y: at.y), rx: radius, ry: radius)
        fill(p, color)
    }
    private static func path(_ points: [SIMD2<Float>]) -> Path {
        var p = Path()
        for (i, q) in points.enumerated() { let q = Point(x: q.x, y: q.y); if i == 0 { p.moveTo(q) } else { p.lineTo(q) } }
        return p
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

/// Colours on a grid, with smooth ways between them.
public struct ColorMesh: Hashable, Sendable {
    let columns: Int, rows: Int
    /// Row by row from the top left, in linear sRGB.
    let colors: [SIMD3<Float>]
    /// A lamp that shines in it: where, as a part of the size, and in which colour.
    let lamp: SIMD2<Float>, lampColor: SIMD3<Float>

    /// - Parameter colors: Row by row, from the top left.
    public init(columns: Int, _ colors: [Color]) {
        precondition(columns > 0 && !colors.isEmpty && colors.count.isMultiple(of: columns), "A mesh needs whole rows")
        self.columns = columns; rows = colors.count / columns; self.colors = colors.map { $0.linear }; lamp = .zero; lampColor = .zero
    }
    public init(_ d: Daylight) { columns = Daylight.columns; rows = Daylight.rows; colors = d.sky; lamp = d.spot; lampColor = d.glow }
}

/// How a symbol is drawn. Written as a chain, like ``TextLook``.
public struct SymbolLook: Hashable, Sendable {
    var symbol = Symbol.circle
    /// How wide and high it is, in points, and how thick, as fonts count that.
    package var size: Float
    var weight: Float = 500
    /// The colour of texts around it, if it is `nil`.
    package var ink: Color?
    var effect = SymbolEffect.none, level: Float = 1
    var draws = false, delay = 0.0
    var cue: UInt64 = 0, reaction = SymbolReaction.bounce

    public static func symbol(_ size: Float) -> SymbolLook { SymbolLook(size: size) }
    /// One that fits to a text.
    public static func beside(_ t: TextLook) -> SymbolLook { SymbolLook(size: (t.size * 1.3).rounded(), weight: Float(t.face.weight) + 50, ink: t.color) }
    private func with(_ change: (inout SymbolLook) -> Void) -> SymbolLook { var l = self; change(&l); return l }
    public func color(_ c: Color?) -> SymbolLook { with { $0.ink = c } }
    /// 400 is regular, 700 is bold.
    public func weight(_ w: Float) -> SymbolLook { with { $0.weight = w } }
    public var bold: SymbolLook { weight(700) }
    /// What it does as long as it is there.
    public func effect(_ e: SymbolEffect) -> SymbolLook { with { $0.effect = e } }
    /// How much of it is lit, layer by layer, from 0 to 1: how loud, how near.
    public func level(_ v: Float) -> SymbolLook { with { $0.level = min(max(v, 0), 1) } }
    /// Lets it be drawn with a pen when it comes, and when it becomes another one.
    public func drawn(after delay: Double = 0) -> SymbolLook { with { $0.draws = true; $0.delay = delay } }
    /// Does something short whenever a value is another one than before.
    public func reaction(_ r: SymbolReaction, on value: some Hashable) -> SymbolLook { with { $0.reaction = r; $0.cue = Identity(value).rawValue } }

    /// How thick its strokes are, in units of its square.
    var thickness: Float { ((0.35 + weight / 330) * 16).rounded() / 16 }
}

/// What an element shows instead of a text.
struct Art: Equatable {
    enum Kind: Equatable {
        case photo(Photo), picture(Picture, Color?), drawing(Drawing), symbol(SymbolLook), mesh(ColorMesh), film(Reel, SIMD2<Float>, turns: Int, moment: Int)
        static func == (a: Kind, b: Kind) -> Bool {
            switch (a, b) {
            case (.photo(let a), .photo(let b)): a === b
            case (.film(let a, let s, let t, let m), .film(let b, let r, let u, let n)): a === b && s == r && t == u && m == n
            case (.picture(let a, let c), .picture(let b, let d)): a === b && c == d
            case (.symbol(let a), .symbol(let b)): a == b
            case (.mesh(let a), .mesh(let b)): a == b
            case (.drawing(let a), .drawing(let b)): a == b
            default: false
            }
        }
    }
    var kind: Kind, fit: Fit
    /// Glass before a photo, whose colour is multiplied with those behind it, and whether left and right are the other way round.
    var tint = Color.white, isMirrored = false
}

extension UI {
    /// A picture, as large as it is, or smaller where there is less room.
    /// - Parameters:
    ///   - label: What is on it, for those who can't see it.
    ///   - tint: Is multiplied with the colours of the photo. What is white in it has this colour, and what is black stays black.
    ///   - isMirrored: Whether left and right are the other way round.
    public mutating func photo(
        _ photo: Photo, _ fit: Fit = .fit, label: String = "", tint: Color = .white, isMirrored: Bool = false, _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        art(Art(kind: .photo(photo), fit: fit, tint: tint, isMirrored: isMirrored), label, style, SIMD2(Float(photo.width), Float(photo.height)), line, column)
    }
    /// A drawing that is sharp at any size.
    public mutating func picture(
        _ picture: Picture, _ color: Color? = nil, label: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        art(Art(kind: .picture(picture, color), fit: .fit), label, style, SIMD2(picture.width, picture.height), line, column)
    }
    /// A symbol. When it becomes another one, one goes out of focus and the other comes into it.
    ///
    ///     ui.symbol(ui[isDone] ? .check : .circle, .symbol(16).bold)
    /// - Parameter label: What it says, for those who can't see it. Next to a text that says it, it needs none.
    public mutating func symbol(
        _ symbol: Symbol, _ look: SymbolLook = .symbol(16), label: String = "", _ style: Style = Style(), line: UInt32 = #line, column: UInt32 = #column
    ) {
        var look = look
        look.symbol = symbol
        var s = style
        // Padding is around it, and doesn't make it smaller.
        let pad = s.box.padding
        if s.box.width == .fit {
            s.box.width = .points(look.size + pad.start + pad.end)
            if s.box.height == .fit { s.box.height = .points(look.size + pad.top + pad.bottom) }
        }
        art(Art(kind: .symbol(look), fit: .fit), label, s, SIMD2(look.size, look.size), line, column)
    }
    /// The pictures of a film. They are painted when it is their time, without anything being done here.
    /// - Parameters:
    ///   - width: How large it is, in pixels as they are seen.
    ///   - quarterTurns: How often it is turned to the right by a quarter before it is seen.
    ///   - moment: Another one than before says that the film was moved to another place, while it rests.
    public mutating func film(
        _ reel: Reel, width: Float, height: Float, quarterTurns: Int = 0, moment: Int = 0, _ fit: Fit = .fit, label: String = "", isMirrored: Bool = false, _ style: Style = Style(),
        line: UInt32 = #line, column: UInt32 = #column
    ) {
        art(Art(kind: .film(reel, SIMD2(width, height), turns: quarterTurns & 3, moment: moment), fit: fit, isMirrored: isMirrored), label, style, SIMD2(width, height), line, column)
    }
    /// Many colours that run into each other.
    public mutating func mesh(_ m: ColorMesh, _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column) {
        art(Art(kind: .mesh(m), fit: .stretch), "", style, .zero, line, column)
    }
    /// The sky at a place and a time, with the sun in it.
    public mutating func sky(_ d: Daylight, _ style: Style = .fills(), line: UInt32 = #line, column: UInt32 = #column) {
        mesh(ColorMesh(d), style, line: line, column: column)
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
