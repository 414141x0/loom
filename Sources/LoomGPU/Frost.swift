// LoomGPU/Frost.swift
// Shaders that go over a whole picture: one that blurs it, and one that cuts a hole in it.

import ShaderDialect
import Shaders
import ShaderShapes

extension Painting {
    private struct Whole: Varyings {
        var at = float2()
        mutating func visit(_ v: inout VaryingVisitor) { v.straight(&at) }
    }
    static let whole = Shader.vertex("loom_whole") { p in
        let u = float2(float(p.vertex & 1), float(p.vertex >> 1))
        return (float4(u.x * 2 - 1, 1 - u.y * 2, 0, 1), Whole(at: u))
    }

    /// Colours become light on the way. Next to them is the square of how bright it is: its mean, less the square of the mean, tells how much is going on there.
    static let blur = Shader.fragment("loom_blur", of: Whole.self) { p, c in
        // From one pixel to the next, along the way in which it is blurred.
        blurred(c.at, step: p.value(), sigma: p.value(), isFirst: p.value(), p.texture())
    }
    @OnGPU private static func blurred(_ at: float2, step: float2, sigma: float, isFirst: uint, _ from: Texture<Float16>) -> half4 {
        let n = min(int(ceil(sigma * 1.4)), 14)
        var sum = float4(), all = float(0)
        for i in (-n)...n {
            let x = float(i) * 2 + 0.5, w = exp(-x * x / (2 * sigma * sigma))
            var t = float4(from.sample(at + step * x, places))
            if isFirst != 0 { t.rgb = SRGB.opened(t.rgb); let y = bright(t.rgb); t.a = y * y }
            sum += t * w; all += w
        }
        return half4(sum / all)
    }

    /// The picture before, with a hole in it. The edge of the hole is a little soft, as that of a drop.
    static let wipe = Shader.fragment("loom_wipe", of: Whole.self) { p, c in
        let size = p.value(float2.self), place = p.value(float2.self), radius = p.value(float.self), opacity = p.value(float.self), scale = p.value(float.self)
        let before = p.texture(of: Float16.self), edge = select(radius > 0, saturate((distance(c.at * size, place) - radius) / (scale * 3) + 0.5), 1)
        let k = half(edge * opacity)
        return half4(before.sample(c.at, Sampler(.nearest)).rgb * k, k)
    }
}
