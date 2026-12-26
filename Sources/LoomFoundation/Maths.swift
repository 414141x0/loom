// LoomFoundation/Maths.swift
// The standard library has none of these in Embedded Swift.

package func exponential(_ x: Double) -> Double {
    if x < -700 { return 0 }
    let k = (x * 1.4426950408889634).rounded(), r = x - k * 0.6931471805599453
    var sum = 1.0, term = 1.0
    for i in 1...13 { term *= r / Double(i); sum += term }
    return Double(sign: .plus, exponent: Int(k), significand: sum)
}

package func sineAndCosine(_ x: Double) -> (sine: Double, cosine: Double) {
    let k = (x / (Double.pi / 2)).rounded(), r = x - k * (Double.pi / 2), q = r * r
    var s = r, c = 1.0, ts = r, tc = 1.0
    for i in 1...9 {
        let n = Double(2 * i)
        tc *= -q / (n * (n - 1)); c += tc
        ts *= -q / (n * (n + 1)); s += ts
    }
    switch Int(k) & 3 { case 0: return (s, c); case 1: return (c, -s); case 2: return (-s, -c); default: return (-c, s) }
}

/// The angle of a place, from -π to π.
package func angle(x: Double, y: Double) -> Double {
    let r = (x * x + y * y).squareRoot()
    if r == 0 { return 0 }
    let c = x / r, s = y / r
    // A guess that is at most 0.01 off, then Newton's method, which triples the digits.
    let a = min(c.magnitude, s.magnitude) / max(c.magnitude, s.magnitude), q = a * a
    var g = a * (0.9998660 + q * (-0.3302995 + q * (0.1801410 + q * (-0.0851330 + q * 0.0208351))))
    if s.magnitude > c.magnitude { g = .pi / 2 - g }
    if c < 0 { g = .pi - g }
    if s < 0 { g = -g }
    for _ in 0..<2 { let (sg, cg) = sineAndCosine(g); g += s * cg - c * sg }
    return g
}
package func arcSine(_ x: Double) -> Double { angle(x: max(1 - x * x, 0).squareRoot(), y: x) }

/// `e` to the power of each, for numbers up to 80.
package func exponential(_ x: SIMD8<Float>) -> SIMD8<Float> {
    let x = pointwiseMax(pointwiseMin(x, SIMD8(repeating: 80)), SIMD8(repeating: -86))
    let k = (x * 1.442695041).rounded(.toNearestOrAwayFromZero), r = x - k * 0.693147181
    // Term by term: as one expression, this takes the compiler forever.
    var p = SIMD8<Float>(repeating: 1.0 / 720)
    for c: Float in [1.0 / 120, 1.0 / 24, 1.0 / 6, 0.5, 1, 1] { p = p * r + c }
    let bits = SIMD8<UInt32>(truncatingIfNeeded: (SIMD8<Int32>(k) &+ 127) &<< 23)
    var two = SIMD8<Float>.zero
    for i in 0..<8 { two[i] = Float(bitPattern: bits[i]) }
    return p * two
}

/// 0 below `a`, 1 above `b`, and a smooth way between.
package func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }

/// A linear value as sRGB has it.
package func sRGB(fromLinear v: Float) -> Float { v <= 0.0031308 ? v * 12.92 : Float(1.055 * power(Double(v), 1 / 2.4) - 0.055) }
/// Between values at places. Before the first and after the last, it is theirs.
package func along(_ stops: [(Double, Double)], _ x: Double) -> Double {
    for (a, b) in zip(stops, stops.dropFirst()) where x < b.0 { return x <= a.0 ? a.1 : a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0) }
    return stops.last?.1 ?? 0
}

package func linear(fromSRGB v: Float) -> Float {
    if v <= 0.04045 { return v / 12.92 }
    return Float(power((Double(v) + 0.055) / 1.055, 2.4))
}
/// For positive numbers.
package func power(_ x: Double, _ y: Double) -> Double { exponential(y * logarithm(x)) }
package func logarithm(_ x: Double) -> Double {
    if x <= 0 { return -700 }
    var m = x.significand, e = Double(x.exponent)
    if m > 1.4142135623730951 { m /= 2; e += 1 }
    let t = (m - 1) / (m + 1), q = t * t
    var sum = 0.0, term = t
    for i in 0..<12 { sum += term / Double(2 * i + 1); term *= q }
    return 2 * sum + e * 0.6931471805599453
}
