// Loom/Style.swift
// What an element looks like, and how much room it takes.

public import ColorKit
import LoomFoundation
import LoomLight
public import LoomLayout

/// A colour in sRGB with its opacity, in four bytes.
public struct Color: Equatable, Hashable, BitwiseCopyable, Sendable {
    /// Red in the lowest byte, then green, blue and opacity.
    public var bits: UInt32
    public init(bits: UInt32) { self.bits = bits }
    public init(_ red: Float, _ green: Float, _ blue: Float, _ opacity: Float = 1) {
        func byte(_ v: Float) -> UInt32 { UInt32(min(max(v, 0), 1) * 255 + 0.5) }
        bits = byte(red) | byte(green) &<< 8 | byte(blue) &<< 16 | byte(opacity) &<< 24
    }
    /// 0xRRGGBB
    public init(_ hex: UInt32) { bits = (hex &>> 16 & 0xFF) | (hex & 0xFF00) | (hex & 0xFF) &<< 16 | 0xFF00_0000 }
    public static let clear = Color(bits: 0), black = Color(0), white = Color(0xFFFFFF)

    public var opacity: Float { Float(bits &>> 24) / 255 }
    /// Red, green, blue and opacity, from 0 to 1.
    var components: SIMD4<Float> { SIMD4<Float>(SIMD4(bits, bits &>> 8, bits &>> 16, bits &>> 24) & 0xFF) / 255 }
    /// - Parameter linear: Red, green and blue in linear sRGB.
    init(linear c: SIMD3<Float>) { let v = ColorCurve.sRGB.encoded(SIMD8(c.x, c.y, c.z, 0, 0, 0, 0, 0)); self.init(v[0], v[1], v[2]) }
    /// Red, green and blue in linear sRGB.
    var linear: SIMD3<Float> { let c = components, v = ColorCurve.sRGB.light(SIMD8(lowHalf: c, highHalf: .zero)); return SIMD3(v[0], v[1], v[2]) }

    /// A colour of any space. What sRGB can't show is brought into it, with its hue and lightness kept.
    public init(_ c: ColorValue) {
        let n = (c.isInside(.sRGB) ? c.converted(to: .sRGB) : c.fitted(to: .sRGB)).numbers
        self.init(n.x, n.y, n.z, c.alpha)
    }
    /// As CSS writes it: `tomato`, `#f80`, `oklch(70% 0.15 30)`.
    public init?(css: String) { guard let c = ColorValue(css: css) else { return nil }; self.init(c) }
    /// With all that can be done with colours: other spaces, contrasts, differences, shades.
    public var value: ColorValue { let c = components; return ColorValue(red: c.x, green: c.y, blue: c.z, alpha: c.w) }
    /// Between this colour and another as the eye sees it, without a grey middle. ``blended(with:_:)`` is quicker, and good enough for what moves.
    public func mixed(with c: Color, by share: Float) -> Color { Color(value.mixed(with: c.value, by: min(max(share, 0), 1))) }

    public var isClear: Bool { bits &>> 24 == 0 }
    /// - Parameters:
    ///   - hue: Where it is on the circle of colours, from 0, which is red, over green and blue to 1, which is red again.
    ///   - saturation: How much colour there is in it. 0 is grey.
    ///   - brightness: 0 is black.
    public init(hue: Float, saturation: Float, brightness: Float, opacity: Float = 1) {
        func part(_ n: Float) -> Float {
            let k = (n + hue * 6).truncatingRemainder(dividingBy: 6)
            return brightness * (1 - saturation * max(0, min(k, 4 - k, 1)))
        }
        self.init(part(5), part(3), part(1), opacity)
    }
    /// What is seen of this colour through glass of another one.
    public func multiplied(by c: Color) -> Color { let v = components * c.components; return Color(v.x, v.y, v.z, v.w) }
    /// A colour on the way to another one, which is at 1.
    public func blended(with c: Color, _ share: Float) -> Color {
        let v = components + (c.components - components) * min(max(share, 0), 1)
        return Color(v.x, v.y, v.z, v.w)
    }
    /// The same colour with more light on it, as at the upper edge of something round.
    public func lighter(_ v: Float) -> Color {
        func up(_ shift: UInt32) -> UInt32 { let c = Float(bits &>> shift & 0xFF); return UInt32(min(max(c + (255 - c) * v, 0), 255)) &<< shift }
        return Color(bits: up(0) | up(8) | up(16) | bits & 0xFF00_0000)
    }
    /// The same colour, of which less can be seen.
    public func opacity(_ v: Float) -> Color { Color(bits: bits & 0xFF_FFFF | UInt32(min(max(opacity * v, 0), 1) * 255 + 0.5) &<< 24) }
}

/// What something above the page takes away from the light on it.
public struct Shadow: Equatable, BitwiseCopyable, Sendable {
    public var color: Color, blur: Float, y: Float
    public init(_ color: Color = Color(0, 0, 0, 0.2), blur: Float = 12, y: Float = 4) { self.color = color; self.blur = blur; self.y = y }
}

/// A sheet of coloured glass: what lets light through, throws some of it back, and has an edge that catches it.
///
/// Over other glass, both colour what is behind. Over texts and pictures it frosts by itself, the more the busier it is there.
/// Whatever is behind it, the ink on it can be read: that is seen to for each pixel.
public struct Glass: Equatable, Hashable, BitwiseCopyable, Sendable {
    /// What it would look like if it were very thick.
    public var color: Color
    /// How much colour there is in it. 0 is window glass.
    public var depth: Float
    /// How milky it is. 0 is clear, 2 hides nearly everything.
    public var frost: Float
    /// How far it stands out, in points. Less than 0 is a hollow.
    public var height: Float
    public init(_ color: Color = .white, depth: Float = 1, frost: Float = 0.5, height: Float = 4) {
        self.color = color; self.depth = depth; self.frost = frost; self.height = height
    }

    /// For things to lie on.
    public static let sheet = Glass(frost: 0.35, height: 5)
    /// For things that float over others.
    public static let floating = Glass(frost: 0.7, height: 14)
    /// For what is filled in.
    public static let hollow = Glass(frost: 0.12, height: -2)
    /// The same in a colour.
    public static func tinted(_ c: Color) -> Glass { Glass(c, depth: 1.3, frost: 1, height: 4) }
    /// How far above what is behind it, in points. Its edges and its shadow show that.
    public func height(_ v: Float) -> Glass { var g = self; g.height = v; return g }
    /// How milky it is, from 0 to 1.
    public func frost(_ v: Float) -> Glass { var g = self; g.frost = v; return g }

    var pigment: Pigment {
        let p = Pigment(masstone: color.linear)
        return Pigment(absorption: p.absorption * max(depth, 0), scattering: max(frost, 0))
    }
    /// How much light is in it at night. A colour that only throws back what little light there is turns to mud: yellow becomes olive. So coloured
    /// glass is lit from behind in the dark, like a church window from outside, the more colour it has.
    var lamp: Float {
        let c = color.linear, most = c.max()
        return most > 0 ? (most - c.min()) / most * 0.85 : 0
    }
    /// Whether it is so dark that what is written on it is written in light ink.
    func hasLightInk(inTheDark: Bool) -> Bool {
        let behind = Spectrum(repeating: inTheDark ? 0.01 + lamp : 0.5), light = Spectrum(repeating: inTheDark ? 0.42 : 0.93)
        return Sheet(pigment).seen(over: behind, in: light).luminance < (inTheDark ? 0.15 : 0.19)
    }
}

/// What is drawn for an element itself.
struct Look: Equatable, BitwiseCopyable, Sendable {
    var fill = Color.clear, fillBelow: Color?
    /// While the pointer is over it, and while it is pressed.
    var hoverFill: Color?, pressFill: Color?
    var border = Color.clear, borderWidth: Float = 0
    var radius: Float = 0
    /// Only as large as the largest circle in it.
    var isCircle = false
    var shadow: Shadow?
    var clips = false
    var glass: Glass?
    /// Whether it goes on to the edge of the window where it is next to it.
    var bleeds = false
    /// How near glass in it has to be to run together, in points.
    var reach: Float = 0
}

/// How an element is arranged and drawn. Styles are written as a chain:
///
///     ui.row(.gap(8).padding(12).fill(ui.theme.surface).radius(10)) { ui in … }
public struct Style: Equatable, BitwiseCopyable, Sendable {
    public var box = BoxStyle()
    var look = Look()
    /// How it moves when its place changes.
    var motion: Animation?
    /// How it is seen: how much, how large, how far turned, and around which point.
    var opacity: Float = 1, scale: Float = 1, turn: Float = 0, pivot = SIMD2<Float>(0.5, 0.5), offset = SIMD2<Float>(0, 0)
    var manner = Manner()
    /// Whether it is in front of those after it, and how much smaller it is the farther it is from the middle of what it is scrolled in.
    var isRaised = false, recedes: Float = 0
    /// Whether texts in it can be chosen.
    var isSelectable = false
    /// With which others it scrolls sideways, or 0.
    var rail: UInt64 = 0
    /// Whether it takes all the room there is if something in it does.
    package var hugs = false
    /// Whether it is only there to hold something: glass in it is on the level of what is around it.
    package var isWrapper = false
    public init() {}
    public static let plain = Style()

    /// Its line around the ground of another one, if it is nothing but a line, and both have the same corners.
    package func bordering(_ ground: Style) -> Style? {
        var line = look
        line.border = .clear; line.borderWidth = 0; line.radius = 0
        guard line == Look(), look.borderWidth > 0, ground.look.borderWidth == 0, look.radius == ground.look.radius else { return nil }
        return with { $0.look = ground.look; $0.look.border = look.border; $0.look.borderWidth = look.borderWidth }
    }

    @inline(__always) func with(_ change: (inout Style) -> Void) -> Style { var s = self; change(&s); return s }

    /// What a menu lies on.
    public static let menu = Style.padding(6).radius(.card).glass(.floating).transition(.menu)

    // MARK: - Room

    /// Between children, and between lines of them.
    public func gap(_ v: Float) -> Style { with { $0.box.gap = v; $0.box.lineGap = v } }
    public func gap(_ v: Float, lines: Float) -> Style { with { $0.box.gap = v; $0.box.lineGap = lines } }
    /// Room around what is in it.
    public func padding(_ v: Float) -> Style { with { $0.box.padding = Edges(v) } }
    public func padding(_ x: Float, _ y: Float) -> Style { with { $0.box.padding = Edges(across: x, along: y) } }
    public func padding(_ e: Edges) -> Style { with { $0.box.padding = e } }
    /// How wide it wants to be.
    public func width(_ v: Length) -> Style { with { $0.box.width = v } }
    public func width(_ v: Float) -> Style { width(.points(v)) }
    /// How high it wants to be.
    public func height(_ v: Length) -> Style { with { $0.box.height = v } }
    public func height(_ v: Float) -> Style { height(.points(v)) }
    public func size(_ w: Float, _ h: Float) -> Style { width(w).height(h) }
    /// Takes all the room that there is.
    public func fills() -> Style { width(.fill).height(.fill) }
    /// It is never smaller than this.
    public func minimum(width: Float = 0, height: Float = 0) -> Style { with { $0.box.minimum = SIMD2(width, height) } }
    /// It is never larger than this.
    public func maximum(width: Float = .infinity, height: Float = .infinity) -> Style { with { $0.box.maximum = SIMD2(width, height) } }
    /// Width by height.
    public func aspect(_ v: Float) -> Style { with { $0.box.aspect = v } }

    /// Where children go along the arrangement if there is room left.
    public func justify(_ a: Alignment) -> Style { with { $0.box.justify = a } }
    /// Where children go across the arrangement.
    public func align(_ a: Alignment) -> Style { with { $0.box.align = a } }
    /// In a parent with a `free` arrangement.
    public func place(_ x: Float, _ y: Float) -> Style { with { $0.box.place = SIMD2(x, y) } }

    /// In front of those after it, as what is lifted.
    public func raised(_ isRaised: Bool = true) -> Style { with { $0.isRaised = isRaised } }
    /// Smaller and fainter the farther it is from the middle of what it is scrolled in. 0.2 is a fifth smaller at the edge.
    public func receding(_ v: Float = 0.2) -> Style { with { $0.recedes = v } }
    /// Whether all in a row are as wide as the widest.
    public func even() -> Style { with { $0.box.isEven = true } }
    /// Moves it from where it belongs. The others don't make room for it.
    public func shift(_ x: Float, _ y: Float) -> Style { with { $0.box.shift = SIMD2(x, y) } }

    // MARK: - Look

    public func fill(_ c: Color) -> Style { with { $0.look.fill = c } }
    /// From one colour at the top to another at the bottom.
    public func fill(_ top: Color, _ bottom: Color) -> Style { with { $0.look.fill = top; $0.look.fillBelow = bottom } }
    /// Its colour under the pointer.
    public func hover(_ c: Color) -> Style { with { $0.look.hoverFill = c } }
    /// Its colour while it is pressed.
    public func pressed(_ c: Color) -> Style { with { $0.look.pressFill = c } }
    /// Makes it a sheet of glass.
    public func glass(_ g: Glass = .sheet) -> Style { with { $0.look.glass = g } }
    /// Glass directly in it is of one liquid: where two are nearer than this, they run together, and their colours mix as paint does.
    public func merges(_ reach: Float = 10) -> Style { with { $0.look.reach = reach } }
    /// A line around it, inside of its edge.
    public func border(_ c: Color, _ width: Float = 1) -> Style { with { $0.look.border = c; $0.look.borderWidth = width } }
    /// How round its corners are, in points. With ``concentric`` they follow those of what it is in, at the distance it has from there.
    public func radius(_ v: Float) -> Style { with { $0.look.radius = v } }
    /// Lets its ground go on to the edges of the window that it is next to, behind the camera and below the line at the bottom of a screen. What is
    /// in it stays where it can be seen and reached, and what is pressed out there goes to what is nearest in it.
    public func bleeds() -> Style { with { $0.look.bleeds = true } }
    /// The largest circle for which there is room, whatever the box.
    public func circle() -> Style { with { $0.look.isCircle = true; $0.look.radius = 1e4 } }
    /// Lets it throw a shadow. Glass does by itself.
    public func shadow(_ s: Shadow = Shadow()) -> Style { with { $0.look.shadow = s } }
    /// Doesn't let anything show outside of it.
    public func clipped() -> Style { with { $0.look.clips = true } }
    /// Lets it scroll sideways together with all others that say the same, as the parts of one long program.
    public func scrolls(with id: some Hashable) -> Style { with { $0.rail = Identity(id).rawValue } }
    /// Lets texts in it be chosen and copied, across all of them. In a list, that goes for rows that aren't in sight as well.
    public func selectable(_ v: Bool = true) -> Style { with { $0.isSelectable = v } }
    public func opacity(_ v: Float) -> Style { with { $0.opacity = v } }
    /// Glides to where it belongs when that is somewhere else than before.
    public func moves(_ a: Animation = .smooth) -> Style { with { $0.motion = a } }

    package func arranged(_ a: Arrangement, justify: Alignment? = nil, align: Alignment? = nil) -> Style {
        with { s in
            s.box.arrangement = a
            if let justify, s.box.justify == .start { s.box.justify = justify }
            if let align, s.box.align == .start { s.box.align = align }
        }
    }
}

// The same, to start a chain with.
extension Style {
    public static func gap(_ v: Float) -> Style { plain.gap(v) }
    public static func gap(_ v: Float, lines: Float) -> Style { plain.gap(v, lines: lines) }
    public static func padding(_ v: Float) -> Style { plain.padding(v) }
    public static func padding(_ x: Float, _ y: Float) -> Style { plain.padding(x, y) }
    public static func width(_ v: Length) -> Style { plain.width(v) }
    public static func width(_ v: Float) -> Style { plain.width(v) }
    public static func height(_ v: Length) -> Style { plain.height(v) }
    public static func height(_ v: Float) -> Style { plain.height(v) }
    public static func size(_ w: Float, _ h: Float) -> Style { plain.size(w, h) }
    public static func fills() -> Style { plain.fills() }
    public static func minimum(width: Float = 0, height: Float = 0) -> Style { plain.minimum(width: width, height: height) }
    public static func maximum(width: Float = .infinity, height: Float = .infinity) -> Style { plain.maximum(width: width, height: height) }
    public static func justify(_ a: Alignment) -> Style { plain.justify(a) }
    public static func align(_ a: Alignment) -> Style { plain.align(a) }
    public static func place(_ x: Float, _ y: Float) -> Style { plain.place(x, y) }
    public static func fill(_ c: Color) -> Style { plain.fill(c) }
    public static func fill(_ top: Color, _ bottom: Color) -> Style { plain.fill(top, bottom) }
    public static func border(_ c: Color, _ width: Float = 1) -> Style { plain.border(c, width) }
    public static func glass(_ g: Glass = .sheet) -> Style { plain.glass(g) }
    public static func merges(_ reach: Float = 10) -> Style { plain.merges(reach) }
    public static func radius(_ v: Float) -> Style { plain.radius(v) }
    public static func opacity(_ v: Float) -> Style { plain.opacity(v) }
    public static func scale(_ v: Float) -> Style { plain.scale(v) }
    public static func transition(_ t: Transition) -> Style { plain.transition(t) }
    public static func moves(_ a: Animation = .smooth) -> Style { plain.moves(a) }
}

extension Style {
    /// Something to take hold of. It is made of ivory, not of glass: whatever is under it, it looks the same.
    static func knob(_ width: Float, _ height: Float) -> Style {
        Style.size(width, height).radius(height / 2).fill(.white, Color(0xE9EAEE)).shadow(Shadow(Color(0, 0, 0, 0.32), blur: 3, y: 1)).moves(.quick)
    }
}

extension Float {
    /// The radius of corners that follow those around them: the outer one less the distance between both.
    public static let concentric: Float = -1
    /// Of what is pressed or written in, of what holds such things, and of what is over everything else. Three are enough: an interface looks made
    /// by one hand if the same kind of thing has the same corners everywhere.
    public static let control: Float = 8, card: Float = 14, sheet: Float = 22
}

/// The colours of an interface. Those of texts and lines follow from the light and from the glass they are on.
public struct Theme: Equatable, BitwiseCopyable, Sendable {
    /// Whether ink is light here.
    public internal(set) var isLight: Bool
    /// Whether the person wants to see more clearly where things end.
    public internal(set) var isStrong = false
    /// The colour of what is most important, of what can't be taken back, and of what everything lies on.
    public internal(set) var accent = Color(0x2F6FED), danger = Color(0xD1343A), canvas = Color(0xF2F2F3)
    package init(isLight: Bool) { self.isLight = isLight }

    /// The same as the colour of a text. In the dark, they are lighter, so that they can be read.
    public var accentText: Color { isLight ? accent.lighter(0.36) : accent }
    public var dangerText: Color { isLight ? danger.lighter(0.42) : danger }
    public var text: Color { isLight ? Color(0xF7F8FA) : Color(0x12141A) }
    /// As faint as it may be to be read everywhere.
    public var secondary: Color { isStrong ? text : text.opacity(isLight ? 0.84 : 0.76) }
    public var separator: Color { text.opacity(isStrong ? 0.5 : 0.14) }
    /// What lies under the pointer, and what is pressed.
    public var hover: Color { text.opacity(0.08) }
    public var press: Color { text.opacity(0.16) }
}
