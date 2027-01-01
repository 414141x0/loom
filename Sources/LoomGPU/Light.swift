// LoomGPU/Light.swift
// Light in eight bands and in three colours.

import ShaderDialect
import Shaders
import ShaderShapes

extension Painting {
    /// Light in eight bands, as `Spectrum` has it.
    struct Bands {
        var a, b: float4
        init(_ a: float4, _ b: float4) { self.a = a; self.b = b }
        /// Light that looks like a colour.
        init(_ c: float3) {
            a = float4([0.05616, -0.042194, -0.131971, -0.101876]) * c.r + float4([-0.061264, 0.334074, 0.78568, 1.05326]) * c.g + float4([1.005104, 0.70812, 0.346291, 0.048616]) * c.b
            b = float4([0.143053, 0.482872, 0.765458, 0.876889]) * c.r + float4([0.916326, 0.536932, 0.188804, 0.044564]) * c.g + float4([-0.059379, -0.019804, 0.045738, 0.078547]) * c.b
        }
        /// The colour that it looks like.
        var seen: float3 {
            let red = dot(a, [0.071546, -0.050098, -0.193851, -0.227322]) + dot(b, [0.116366, 0.329446, 0.601943, 0.35197])
            let green = dot(a, [-0.081427, 0.025924, 0.198313, 0.423909]) + dot(b, [0.359939, 0.103115, 0.001338, -0.031111])
            let blue = dot(a, [0.799622, 0.239053, 0.076119, -0.033791]) + dot(b, [-0.046062, -0.019395, -0.012297, -0.003249])
            return float3(red, green, blue)
        }
    }

    static func bright(_ c: float3) -> float { dot(c, [0.2126, 0.7152, 0.0722]) }

    /// Lightness, and two axes of colour, as eyes have them (OKLab).
    static func lab(_ color: float3) -> float3 {
        let c = max(color, 0)
        let q = pow(float3(dot(c, [0.4122215, 0.5363325, 0.0514460]), dot(c, [0.2119035, 0.6806995, 0.1073970]), dot(c, [0.0883025, 0.2817188, 0.6299787])), 1.0 / 3)
        return float3(dot(q, [0.2104543, 0.7936178, -0.0040720]), dot(q, [1.9779985, -2.4285922, 0.4505937]), dot(q, [0.0259040, 0.7827718, -0.8086758]))
    }
    static func unlab(_ c: float3) -> float3 {
        let p = float3(dot(c, [1, 0.3963378, 0.2158038]), dot(c, [1, -0.1055613, -0.0638542]), dot(c, [1, -0.0894842, -1.2914855])), q = p * p * p
        return float3(dot(q, [4.0767417, -3.3077116, 0.2309699]), dot(q, [-1.2684380, 2.6097574, -0.3413194]), dot(q, [-0.0041961, -0.7034186, 1.7076147]))
    }
    /// Colours on a grid, at a place from 0 to 1. Between them goes a curve without corners.
    static func blended(_ u: float2, _ m: Reads<SIMD4<Float>>) -> float3 {
        let size = m[0].xy, p = saturate(u) * (size - 1), i = floor(p), f = p - i, g = 1 - f, columns = int(size.x), rows = int(size.y)
        let near = (3 * f * f * f - 6 * f * f + 4) / 6, far = (3 * g * g * g - 6 * g * g + 4) / 6, weights = [g * g * g / 6, near, far, f * f * f / 6]
        var sum = float3()
        for (y, down) in weights.enumerated() {
            let r = clamp(int(i.y) + int(y - 1), 0, rows - 1) * columns
            var row = float3()
            for (x, across) in weights.enumerated() { row += across.x * m[uint(2 + r + clamp(int(i.x) + int(x - 1), 0, columns - 1))].rgb }
            sum += down.y * row
        }
        return sum
    }

    /// Makes sure that light or dark ink can be read. `limits` are the least light under dark ink, and the most under light ink.
    @OnGPU static func readable(_ light: float3, isLight: bool, _ limits: float2) -> float3 {
        let before = bright(light), least = limits.x, most = limits.y
        if isLight { return before > most ? light * (most / before) : light }
        if before >= least { return light }
        // More of the same light, and white only when a screen has no more of it: so yellow stays yellow.
        let c = light * min(least / max(before, 1e-4), max(1 / max(Shaders.most(light), 1e-4), 1)), y = bright(c)
        return y < least ? c + (1 - c) * ((least - y) / (1 - y)) : c
    }

    /// Light that was meant for brighter screens, or for more colours than sRGB has. `kind.x` is how it was written down: 1 as it is on usual screens, 2 as what the eye can just tell apart,
    /// up to 10000 candelas, 3 as a camera sees it. `kind.y` is 1 for the colours of Display P3 and 2 for those of BT.2020.
    @OnGPU static func shown(_ numbers: float3, _ kind: float4) -> float3 {
        if kind.x == 0 { return saturate(numbers) }
        var c = max(numbers, 0), peak = float(1)
        if kind.x == 2 {
            let p = pow(c, 1 / 78.84375)
            c = pow(max(p - 0.8359375, 0) / (18.8515625 - 18.6875 * p), 1 / 0.1593017578125) * (10000.0 / 203); peak = 1000.0 / 203
        } else if kind.x == 3 {
            c = select(c <= 0.5, c * c / 3, (exp((c - 0.55991073) / 0.17883277) + 0.28466892) / 12)
            c *= pow(max(dot(c, [0.2627, 0.678, 0.0593]), 1e-6), 0.2) * (1000.0 / 203); peak = 1000.0 / 203
        } else { c = SRGB.opened(c) }
        if kind.y == 1 { c = float3(dot(c, [1.2249402, -0.2249402, 0]), dot(c, [-0.0420570, 1.0420570, 0]), dot(c, [-0.0196376, -0.0786361, 1.0982736])) }
        if kind.y == 2 { c = float3(dot(c, [1.6604910, -0.5876411, -0.0728499]), dot(c, [-0.1245505, 1.1328999, -0.0083494]), dot(c, [-0.0181508, -0.1005789, 1.1187297])) }
        if peak > 1 {
            // Up to half as bright as white, all stays as it is. What is brighter comes closer and closer to white, and keeps its hue.
            let brightest = max(most(c), 1e-5), x = (brightest - 0.5) / 0.5, end = (peak - 0.5) / 0.5
            if brightest > 0.5 { c *= (0.5 + 0.5 * x * (1 + x / (end * end)) / (1 + x)) / brightest }
        }
        // Colours that there aren't get a little greyer instead of being cut off.
        let y = bright(max(c, 0)), low = least(c), high = most(c)
        var k = float(1)
        if low < 0 { k = min(k, y / max(y - low, 1e-5)) }
        if high > 1 { k = min(k, max(1 - y, 0) / max(high - y, 1e-5)) }
        return SRGB.closed(y + (c - y) * k)
    }
}
