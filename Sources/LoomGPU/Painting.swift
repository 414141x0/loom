// LoomGPU/Painting.swift
// The one shader that paints everything: what it gets, where the corners are, and what each pixel looks like.

import Loom
import ShaderDialect
import Shaders
import ShaderShapes

/// The shaders that paint an interface.
///
/// Corners are cut off at the clip before there are any pixels, so that clips cost nothing and never split the draw.
/// Distances are computed in pixels of the screen, so that edges are one pixel soft at any scale.
///
/// What is painted already is read from the tile that is being worked on. So glass takes the light from behind it as it is, in eight bands, and nothing has to be
/// copied. Only floating glass looks at a small, blurred picture of what is behind it.
enum Painting {
    /// Places for pages of the atlas, of each kind.
    static let pages = 8, colorPages = 12
    /// How many films can be seen at once. Where textures have to be bound, there is only room for two of them.
    static func films(isBound: Bool) -> Int { isBound ? 2 : 8 }

    /// - Parameter isBound: Whether this is for simulators, whose textures have to be bound, and where shaders can't read what is painted already. There, glass at rest takes the light
    ///   of the canvas, whatever is behind it, and the GPU lays one over the other.
    static func corners(isBound: Bool) -> Shader { .vertex("loom_corners") { corner($0, Arguments($0, isBound: isBound)) } }
    static func pixels(isBound: Bool) -> Shader { .fragment("loom_pixels", of: Corner.self) { pixel($0, $1, Arguments($0, isBound: isBound), isBound: isBound) } }

    /// An ``Instance``, as it is in memory.
    struct Instance: BitwiseCopyable {
        /// Left, top, right and bottom, in quarters of a pixel.
        var frame: SIMD4<Int16>
        var color, other: SIMD4<UInt8>
        /// In the atlas: x, y, width and height.
        var source: SIMD4<UInt16>
        var space: UInt16, kind: UInt8, detail: UInt8, radius: UInt16, blur: UInt16
    }
    /// A ``SpaceRecord``, as it is in memory.
    struct Space: BitwiseCopyable {
        var offset: SIMD2<Float>, scale: Float, opacity: Float, clip: SIMD4<Float>, radius: Float, frost: Float, turn: SIMD2<Float>
    }

    /// What both shaders get.
    struct Arguments {
        let instances: Reads<Instance>, spaces: Reads<Space>
        /// The light, and the tables that begin in it at `materials`, `panes` and so on.
        let light: Reads<SIMD4<Float>>
        let size: float2
        /// How many pixels of the screen are in one that is drawn.
        let grain: float
        let materials, panes, meshes, signs, lines: uint
        let masks: Textures<Float16>, colors: Textures<Float16>, frosts: Textures<Float16>
        /// For each film, how its numbers become red, green and blue, and what light those are.
        let mixes: Reads<SIMD4<Float>>
        /// Brightness and both colours of each film.
        let films: Textures<Float>

        init(_ p: some ShaderInputs, isBound: Bool) {
            instances = p.reads(of: Instance.self); spaces = p.reads(of: Space.self); light = p.reads(float4.self)
            size = p.value(); grain = p.value()
            materials = p.value(); panes = p.value(); meshes = p.value(); signs = p.value(); lines = p.value()
            masks = p.textures(count: pages); colors = p.textures(count: colorPages); frosts = p.textures(count: 3)
            mixes = p.reads(float4.self); films = p.textures(of: Float.self, count: Painting.films(isBound: isBound) * 3)
        }
    }

    /// What the pixels get to know from the corners.
    struct Corner: Varyings {
        /// From the middle of a box, or in the atlas.
        var at = float2()
        /// Multiplied by their opacity.
        var color = half4(), other = half4()
        /// Half of its size. For films, how much of them is in a pixel.
        var extent = float2()
        /// The radius, border or blur or height, the scale, and the radius of the clip.
        var shape = float4()
        /// The kind and the page.
        var which = ushort2()
        var space = uint()
        /// The kind of glass, and its place among those that run together, from 1.
        var pane = uint2()
        var box: RoundedBox { RoundedBox(extent: extent, radius: shape.x) }
        mutating func visit(_ v: inout VaryingVisitor) {
            v.straight(&at); v.flat(&color); v.flat(&other); v.flat(&extent); v.flat(&shape); v.flat(&which); v.flat(&space); v.flat(&pane)
        }
    }

    @OnGPU private static func corner(_ p: VertexInputs, _ a: Arguments) -> (float4, Corner) {
        let i = a.instances[p.instance], s = a.spaces[uint(i.space)], kind = uint(i.kind), detail = uint(i.detail)
        let frame = float4(i.frame) / 4, unit = float2(float(p.vertex & 1), float(p.vertex >> 1)), size = frame.zw - frame.xy
        let blur = float(i.blur) / 4, other = uint(bitsOf: i.other), scale = s.scale, clip = s.clip, turn = s.turn

        // A little more than the thing itself, for what is soft around it.
        var grow = kind == .shadow ? blur * 3 : kind == .box || kind == .gradient ? 0.5 / scale : float(0)
        if kind == .glass {
            grow = detail & 8 != 0 ? 0.5 / scale : blur * 2.6 + 1
            if other >> 16 != 0 { grow = max(grow, a.light[a.panes + ((other >> 16) - 1) * 5 + 1].y / scale + 1) }
        }
        if kind == .symbol { grow = size.x * 0.2 }

        let isTurned = turn.y != 0
        var q = (frame.xy + unit * size + (unit * 2 - 1) * grow) * scale
        var on = s.offset + (isTurned ? float2(q.x * turn.x - q.y * turn.y, q.x * turn.y + q.y * turn.x) : q)
        // What is turned is cut off pixel by pixel.
        if !isTurned { on = clamp(on, clip.xy, max(clip.zw, clip.xy)); q = on - s.offset }

        var inside = q / scale - frame.xy, extent = size / 2
        if (kind == .picture && i.other.x == 1) || (kind == .film && i.other.x & 4 != 0) { inside.x = size.x - inside.x }
        let source = float4(i.source), stored = source.xy + inside * source.zw / max(size, 0.01)
        var at = kind == .mask || kind == .distance || kind == .picture ? stored : inside - extent
        if kind == .film {
            // From the corner of what is seen to that of what is stored.
            let u = stored / 65535, grain = source.zw / 65535 / max(size * scale, 0.01), turns = uint(i.other.x & 3)
            at = turns == 1 ? float2(u.y, 1 - u.x) : turns == 2 ? 1 - u : turns == 3 ? float2(1 - u.y, u.x) : u
            extent = turns & 1 != 0 ? grain.yx : grain
        }

        var c = Corner()
        let color = half4(i.color) / 255, second = half4(i.other) / 255, opacity = half(s.opacity), border = float(detail) / 4
        c.at = at; c.extent = extent
        c.color = half4(color.rgb * color.a, color.a) * opacity
        c.other = half4(second.rgb * second.a, second.a) * opacity
        let second4 = kind == .shadow || kind == .glass ? blur : kind == .distance ? float(bitsOf: other) * scale : border
        c.shape = float4(min(float(i.radius) / 4, min(extent.x, extent.y)), second4, scale, isTurned ? max(s.radius, 0.01) : s.radius)
        c.which = ushort2(ushort(kind), kind == .box || kind == .gradient || kind == .shadow ? 0 : ushort(detail))
        c.pane = uint2(other & 0xFFFF, other >> 16)
        c.space = uint(i.space)
        // What can't be seen has no pixels.
        let place = float4(on.x / a.size.x * 2 - 1, 1 - on.y / a.size.y * 2, 0, 1)
        return (s.opacity <= 0 ? float4(2, 2, 0, 1) : place, c)
    }

    @OnGPU private static func pixel(_ p: FragmentInputs, _ c: Corner, _ a: Arguments, isBound: Bool) -> half4 {
        let kind = uint(c.which.x), at = p.position.xy * a.grain, isGlass = kind == .glass
        let under = isBound ? half4(half3(SRGB.closed(a.light[5].rgb)), 1) : p.painted(half4.self)

        var out: half4
        if kind == .box || kind == .gradient { out = box(c, a) }
        else if kind == .mask { out = c.color * mask(c, a) }
        else if kind == .shadow { out = c.color * half(c.box.blurred(at: c.at, sigma: max(c.shape.y, 0.25))) }
        else if isGlass { out = glass(p, c, a, under: float3(under.rgb), isBound: isBound) }
        else if kind == .picture { out = a.colors[uint(c.which.y)].sample(c.at, pixels) * c.color }
        else if kind == .distance {
            let far = (float(a.masks[uint(c.which.y)].sample(c.at, pixels).r) * 255 - 128) / 127
            out = c.color * half(saturate(far * c.shape.y / a.grain + 0.5))
        }
        else if kind == .mesh { out = mesh(c, a, at: at) }
        else if kind == .symbol {
            let unit = c.extent.x / 12, number = c.pane.x + c.pane.y << 16
            out = c.color * half(symbol(c.at / unit + 12, pixel: a.grain / (unit * c.shape.z), a.light.from(a.signs + number * 26), a.light.from(a.lines)))
        }
        else { out = film(c, a) }

        // How much of it the clip leaves. Most have no round one.
        var inside = half(1)
        if c.shape.w > 0 {
            let k = a.spaces[c.space].clip
            inside = half(RoundedBox(extent: (k.zw - k.xy) / 2, radius: c.shape.w).edge(at: at - (k.xy + k.zw) / 2, depth: 2).coverage(pixel: a.grain))
        }
        if isBound { return out * inside * (isGlass ? c.color.a : 1) }
        // Glass knows what it is over. It shows as much as its space does.
        return isGlass ? half4(mix(under.rgb, out.rgb, c.color.a * inside), 1) : out * inside + under * (1 - out.a * inside)
    }

    // MARK: What there is

    /// Places in pixels, and places from 0 to 1.
    static let pixels = Sampler(.linear, inPixels: true), places = Sampler(.linear)

    @OnGPU private static func box(_ c: Corner, _ a: Arguments) -> half4 {
        let d = c.box.edge(at: c.at, depth: c.shape.y + 2 / c.shape.z).distance * c.shape.z
        var fill = c.color
        if c.which.x == ushort(1) { fill = mix(c.color, c.other, half(saturate(c.at.y / (2 * c.extent.y) + 0.5))) }
        else if c.shape.y > 0 {
            let border = half(saturate(d + c.shape.y * c.shape.z + 0.5))
            fill = fill * (1 - c.other.a * border) + c.other * border
        }
        return fill * half(saturate(0.5 - d / a.grain))
    }

    @OnGPU private static func mask(_ c: Corner, _ a: Arguments) -> half {
        let page = a.masks[uint(c.which.y)]
        func look(_ x: float, _ y: float) -> half { page.sample(c.at + float2(x, y), pixels).r }
        if a.grain == 1 { return look(0, 0) }
        // Four looks between pixels see all sixteen that a small pixel covers.
        return (look(-1, -1) + look(1, -1) + look(-1, 1) + look(1, 1)) / 4
    }

    @OnGPU private static func film(_ c: Corner, _ a: Arguments) -> half4 {
        let n = uint(c.which.y)
        if n * 3 >= a.films.count { return half4(0, 0, 0, 1) * c.color.a }
        let bright = a.films[n * 3], blue = a.films[n * 3 + 1], red = a.films[n * 3 + 2], size = float2(bright.size)
        // If there are fewer of the colours, they lie over every other column, and between two rows.
        let u = c.at, v = u + float2(blue.width < bright.width ? 0.25 / float(blue.width) : 0, 0), grain = c.extent * a.grain
        // Where a pixel of the screen covers more than one of the film, one look isn't enough.
        let far = select(grain * size > 1.25, grain / 4, float2())
        let brightness = if any(far > 0) {
            (bright.sample(u - far, places).r + bright.sample(u + far * [1, -1], places).r + bright.sample(u + far * [-1, 1], places).r + bright.sample(u + far, places).r) / 4
        } else { bright.sample(u, places).r }
        let t = float4(brightness, blue.sample(v, places).r, red.sample(v, places).r, 1), m = a.mixes.from(n * 4)
        return half4(half3(shown(float3(dot(m[0], t), dot(m[1], t), dot(m[2], t)), m[3])), 1) * c.color
    }

    @OnGPU private static func mesh(_ c: Corner, _ a: Arguments, at: float2) -> half4 {
        let m = a.light.from(a.meshes + c.pane.x + c.pane.y << 16), size = c.extent * 2, u = c.at / size + 0.5, head = m[0], lamp = m[1].rgb
        let far = length((u - head.zw) * size / max(size.x, size.y))
        var light = blended(u, m) + lamp * (0.5 * exp(-far * 14) + 0.16 * exp(-far * 4))
        // A lamp never makes what is written there hard to read.
        if any(lamp > 0) { light = readable(light, isLight: a.light[0].z == 0, a.light[2].xy) }
        let cover = if c.shape.x > 0 { c.box.edge(at: c.at, depth: 2 / c.shape.z).coverage(pixel: a.grain / c.shape.z) } else { float(1) }
        return half4(half3(SRGB.closed(light) + dither(at: at) / 255), 1) * half(cover) * c.color.a
    }
}

extension uint {
    /// Whether it is the number of a kind.
    static func == (a: uint, b: Instance.Kind) -> bool { a == uint(UInt32(b.rawValue)) }
}
