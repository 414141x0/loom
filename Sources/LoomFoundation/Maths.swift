// LoomFoundation/Maths.swift
// Ways between numbers.

/// 0 below `a`, 1 above `b`, and a smooth way between.
package func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
/// Between values at places. Before the first and after the last, it is theirs.
package func along(_ stops: [(Double, Double)], _ x: Double) -> Double {
    for (a, b) in zip(stops, stops.dropFirst()) where x < b.0 { return x <= a.0 ? a.1 : a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0) }
    return stops.last?.1 ?? 0
}
