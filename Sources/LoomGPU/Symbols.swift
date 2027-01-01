// LoomGPU/Symbols.swift
// How much ink a pixel of a symbol has, from the strokes that it is made of.

import ShaderDialect
import Shaders

extension Painting {
    /// How far a point is from the drawn part of a stroke, and whether the stroke goes around it.
    @OnGPU private static func along(_ p: float2, _ line: Reads<SIMD4<Float>>, count: uint, drawn: float2) -> (float, bool) {
        var d = float(1e9), isInside = bool(false)
        for i in 0..<count {
            let g = line[i * 2], h = line[i * 2 + 1], t = saturate((drawn - h.y) / max(h.z - h.y, 1e-6))
            if t.y <= t.x { continue }
            if h.x == 0 {
                let a = mix(g.xy, g.zw, t.x), b = mix(g.xy, g.zw, t.y), e = b - a, q = p - a
                d = min(d, length(q - e * saturate(dot(q, e) / max(dot(e, e), 1e-6))))
                let crosses = p.x < a.x + (p.y - a.y) / (b.y - a.y) * e.x
                if (a.y > p.y) != (b.y > p.y) && crosses { isInside = !isInside }
            } else {
                let begin = g.z + g.w * t.x, turn = g.w * (t.y - t.x), start = begin + min(turn, 0), sweep = abs(turn), r = h.x, q = p - g.xy, round = float(6.2831853)
                func isWithin(_ angle: float) -> bool { fmod(fmod(angle - start, round) + round, round) <= sweep }
                let a = r * float2(cos(start), sin(start)), b = r * float2(cos(start + sweep), sin(start + sweep))
                d = min(d, sweep >= 6.283 || isWithin(atan2(q.y, q.x)) ? abs(length(q) - r) : min(length(q - a), length(q - b)))
                if abs(q.y) < r {
                    let x = sqrt(r * r - q.y * q.y)
                    if q.x < x && isWithin(atan2(q.y, x)) { isInside = !isInside }
                    if q.x < -x && isWithin(atan2(q.y, -x)) { isInside = !isInside }
                }
            }
        }
        return (d, isInside)
    }
    /// How much ink there is at a place in the square of a symbol, which is 24 units wide. `pixel` is how many of them a pixel has.
    @OnGPU static func symbol(_ p: float2, pixel: float, _ sign: Reads<SIMD4<Float>>, _ lines: Reads<SIMD4<Float>>) -> float {
        let head = sign[0], more = sign[1], weight = head.x, soft = pixel + head.z, turn = more.yz, q = (p - 12) / more.x
        let on = float2(q.x * turn.x + q.y * turn.y, q.y * turn.x - q.x * turn.y) * float2(head.w, 1)
        var ink = float(0)
        for i in 0..<uint(head.y) {
            let l = sign[2 + i * 3], m = sign[3 + i * 3]
            if l.w <= 0 { continue }
            let (far, isInside) = along(on / m.z + 12, lines.from(uint(l.x)), count: uint(l.y), drawn: m.xy), d = far * m.z
            if l.z == 2 { ink *= 1 - saturate(0.5 - (d - weight * 1.5) / soft); continue }
            let inside = isInside ? -d : d, cover = saturate(0.5 - (l.z == 1 ? inside : d - weight / 2) / soft) * l.w
            ink = max(ink, cover) + min(ink, cover) * (1 - max(ink, cover)) * (l.w < 1 ? 0.5 : 0)
        }
        return ink * more.w
    }
}
