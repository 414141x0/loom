// LoomGPU/Glass.swift
// Glass: what light does in it, and where several pieces run together.

import ShaderDialect
import Shaders
import ShaderShapes

extension Painting {
    /// What a sheet does in four bands: how much passes, and how much comes back. The same as `Sheet`.
    private static func sheet(_ k: float4, _ s: float) -> (passes: float4, returns: float4) {
        let a = k + s, b = max(sqrt(k * (k + 2 * s)), 1e-3), x = exp(-b), e = x * x, whole = a * (1 - e) + b * (1 + e)
        return (2 * x * b / whole, s * (1 - e) / whole)
    }

    /// What glass is made of: how much light it takes away in each band, how much it scatters, whether ink on it is light, and how much light it gives.
    private struct Material {
        @Local var k0: float4
        @Local var k1: float4
        @Local var s: float
        @Local var ink: float
        @Local var lamp: float
        init() { k0 = float4(); k1 = float4(); s = 0; ink = 0; lamp = 0 }
        init(_ m: Reads<SIMD4<Float>>) { k0 = m[0]; k1 = m[1]; let more = m[2]; s = more.x; ink = more.y; lamp = more.z }
        func add(_ m: Material, _ share: float) { k0 += share * m.k0; k1 += share * m.k1; s += share * m.s; ink += share * m.ink; lamp += share * m.lamp }

        /// What it looks like with light from behind, and with what comes back from it in front.
        func lit(_ light: Bands, _ scatter: float, _ front: Bands) -> float3 {
            let (pass0, back0) = sheet(k0, scatter), (pass1, back1) = sheet(k1, scatter)
            return Bands(pass0 * light.a + back0 * front.a, pass1 * light.b + back1 * front.b).seen
        }
        /// Light from behind. The lamp is seen where nothing brighter is.
        func behind(_ from: float3) -> Bands { Bands(from + lamp * saturate(1 - bright(from) * 4)) }
    }
    /// What there is at a pixel of glass.
    private struct Body {
        /// How far outside it is, and which way its edge faces.
        @Local var distance: float
        @Local var normal: float2
        let material: Material
        /// Whether it is this one that has to paint the pixel.
        @Local var isMine: bool
        /// How much lighter and more colourful it is than paint would be.
        @Local var clean: float2
        init() { distance = 0; normal = float2(); material = Material(); isMine = true; clean = float2(1, 1) }
        func take(_ e: Edge) { distance = e.distance; normal = e.normal }
    }

    /// Left, top, right and bottom of a piece, and its radius.
    private static func edge(of box: float4, _ radius: float, _ at: float2) -> Edge { RoundedBox(extent: (box.zw - box.xy) / 2, radius: radius).edge(at: at - (box.xy + box.zw) / 2, depth: 40) }

    /// Glass that runs together. How near each one is, on a scale that falls off by `e`, says three things at once: where the common edge is, which way it faces, and how much of whose
    /// pigment is there.
    @OnGPU private static func body(_ at: float2, _ me: uint, _ panes: Reads<SIMD4<Float>>, _ materials: Reads<SIMD4<Float>>, canvas: float3, front: Bands) -> Body {
        let own = panes.from(me * 5), head = own[1], near = own[3], far = own[4], count = uint(head.w)
        let ds = room(float.self, count: 9), ns = room(float2.self, count: 9), kinds = room(uint.self, count: 9)
        let b = Body()
        var nearest = float(1e9)
        for i in 0...count {
            let k = i == 0 ? me : uint(i <= 4 ? near[i - 1] : far[i - 5]), p = panes.from(k * 5), box = p[0], more = p[1]
            let e = edge(of: box, more.x, at)
            ds[i] = e.distance; ns[i] = e.normal; kinds[i] = uint(more.z)
            nearest = min(nearest, e.distance)
            // Each pixel belongs to the nearest, so that none is painted twice.
            if i > 0 && (e.distance < ds[0] || (e.distance == ds[0] && k < me)) { b.isMine = false }
        }
        if b.isMine {
            let soft = max(head.y / 1.386, 0.01), least = nearest
            // Like exp(-x), and 0 from 2.5 on: who is far away doesn't pull at the edge.
            func share(_ i: uint) -> float { saturate(1 - (ds[i] - least) / (2.5 * soft)) }
            var sum = float(0), shares = float(0), n = float2(), isMixed = bool(false)
            for i in 0...count {
                let w = pow(share(i), 2.5), c = pow(share(i), 1.5)
                sum += w; n += w * ns[i]
                shares += c; b.material.add(Material(materials.from(kinds[i] * 3)), c)
                if i > 0 && c > 0 && kinds[i] != kinds[0] { isMixed = true }
            }
            b.distance = least - soft * log(sum); b.normal = length(n) > 1e-3 ? normalize(n) : float2()
            b.material.add(b.material, 1 / shares - 1)
            if isMixed {
                // Paint gets darker and greyer than what it is mixed of. The hue is that of paint; how light and how colourful it is stays between both.
                func look(_ m: Material) -> float2 { let l = lab(m.lit(m.behind(canvas), m.s, front)); return float2(l.x, length(l.yz)) }
                var all = float2(), strongest = float(0)
                for i in 0...count {
                    let c = pow(share(i), 1.5)
                    if c <= 0 { continue }
                    all += c * look(Material(materials.from(kinds[i] * 3))); strongest = max(strongest, c)
                }
                b.clean = clamp(all * float2(1, 0.8 + 0.2 * strongest / shares) / shares / max(look(b.material), 1e-3), float2(0.5, 0.5), float2(2, 2.5))
            }
            // Where they lie side by side, their edge stays straight.
            let hull = edge(of: own[2], head.x, at)
            if hull.distance > b.distance { b.take(hull) }
        }
        return b
    }

    @OnGPU static func glass(_ p: FragmentInputs, _ c: Corner, _ a: Arguments, under: float3, isBound: Bool) -> half4 {
        let at = p.position.xy * a.grain, sky = a.light[0], sunlight = a.light[1].rgb, limits = a.light[2].xy, front = Bands(a.light[3], a.light[4])
        let materials = a.light.from(a.materials), scale = c.shape.z, flags = uint(c.which.y)
        let b = Body()
        if c.pane.y != 0 {
            let found = body(at, c.pane.y - 1, a.light.from(a.panes), materials, canvas: a.light[5].rgb, front: front)
            b.distance = found.distance; b.normal = found.normal; b.isMine = found.isMine; b.clean = found.clean; b.material.add(found.material, 1)
        } else {
            b.take(c.box.edge(at: c.at, depth: 40 / scale)); b.distance *= scale; b.material.add(Material(materials.from(c.pane.x * 3)), 1)
        }
        if !b.isMine { p.discard(); return half4() }

        let isHollow = flags & 8 != 0, isLight = b.material.ink > 0.5, isDay = sky.z > 0, d = b.distance, n = b.normal, m = b.material
        let height = c.shape.y * scale, cover = saturate(0.5 - d / a.grain), light = SRGB.opened(under)

        // Its shadow lies away from the sun, and has some of the colour that comes through.
        var behind = light, dark = float(0)
        if cover < 1 && !isHollow {
            let tint = max(Bands(sheet(m.k0, m.s).passes, sheet(m.k1, m.s).passes).seen, 0), q = -sky.xy * height * 0.7, wide = height * 0.85 + 0.5
            dark = (isDay ? 0.34 : 0.5) * (1 - smoothstep(-wide, wide, d - dot(n, q))) + 0.12 * (1 - smoothstep(-1, wide * 0.4, d))
            behind *= 1 - dark * (1 - tint / max(most(tint), 1e-3) * 0.35)
        }
        var result = behind
        if cover > 0 {
            let bevel = clamp(height * 0.9, 1.5, 18 * max(scale, 1)), rim = saturate(1 + d / bevel), bend = rim * rim * rim, frost = uint(a.spaces[c.space].frost)
            var from = light, s = m.s
            if flags & 1 != 0 && frost > 0 {
                // Bent at the rim, as by a drop.
                let f = float4(a.frosts[frost - 1].sample((at - n * bend * bevel * 1.6) / a.size, places))
                from = f.rgb
                // The more there is going on behind it, the milkier it gets.
                s += sqrt(max(f.a - bright(from) * bright(from), 0)) * 5 + 0.15
            }
            var lit = m.lit(m.behind(from), s, front)
            if any(b.clean != 1) { lit = max(unlab(lab(lit) * b.clean.xyy), 0) }
            if flags & 2 != 0 { lit += isLight ? 0.05 : 0.06 }
            if flags & 4 != 0 { lit *= 0.86 }
            // Its edge faces the light on one side and not on the other. In a hollow, it is the other way round.
            let facing = dot(n, sky.xy) * (isHollow || flags & 4 != 0 ? -1 : 1), towards = max(facing, 0), away = max(-facing, 0)
            let shine = mix(float3(isDay ? 1 : 0.55), sunlight, 0.5 * saturate(max(sunlight.r, sunlight.b)))
            lit += shine * bend * towards * (isDay ? 0.22 : 0.07)
            lit *= 1 - bend * away * (isHollow ? 0.35 : 0.2)
            lit = max(lit, 0)
            lit = mix(readable(lit, isLight: false, limits), readable(lit, isLight: true, limits), m.ink)
            // A thin line of light runs along it, brightest towards the sun, and weaker where it leaves on the other side.
            let line = smoothstep(-2.2, -0.6, d) * (isHollow ? 0.35 : 1), glint = 0.16 + 0.6 * towards * towards + 0.22 * away * away
            lit = mix(lit, max(lit, shine * (isDay ? 1 : 0.75)), line * glint * (isLight && isDay ? 0.7 : 1))
            result = mix(behind, lit, cover)
        }
        let out = half3(SRGB.closed(result) + dither(at: at) / 255)
        return isBound ? half4(out * half(cover), half(cover + dark * (1 - cover))) : half4(out, 1)
    }
}
