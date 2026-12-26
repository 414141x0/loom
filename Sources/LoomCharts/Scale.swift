// LoomCharts/Scale.swift
// From values to places, and to the words beside them.

public import Loom

/// The values that a chart has room for, with round numbers to compare them to.
public nonisolated struct Scale: Equatable, Sendable {
    public let from: Double, to: Double
    /// Round numbers, of which each is as far from the next: 1, 2 or 5 times a power of ten.
    public let ticks: [Double]
    let step: Double

    /// A scale that all values fit on.
    /// - Parameters:
    ///   - range: The smallest and the largest value.
    ///   - count: About how many ticks there is room for.
    ///   - isRounded: Whether it ends at ticks. Otherwise it ends where the values do.
    public init(_ range: ClosedRange<Double>, count: Int = 4, isRounded: Bool = true) {
        let low = range.lowerBound.isFinite ? range.lowerBound : 0, high = range.upperBound.isFinite ? range.upperBound : 1
        // Values that are all the same are in the middle.
        let span = high > low ? high - low : max(low.magnitude, 1), from = high > low ? low : low - span / 2, to = from + span
        let step = Self.round(span / Double(max(count, 1)))
        let first = (from / step).rounded(isRounded ? .down : .up), last = (to / step).rounded(isRounded ? .up : .down)
        self.step = step
        ticks = first <= last ? (0...min(Int(last - first), 100)).map { (first + Double($0)) * step } : []
        self.from = isRounded ? first * step : from; self.to = isRounded ? last * step : to
    }
    /// The next larger round number.
    private static func round(_ v: Double) -> Double {
        var unit = 1.0
        while unit * 10 <= v { unit *= 10 }
        while unit > v { unit /= 10 }
        return unit * (v <= unit * 1.0001 ? 1 : v <= unit * 2 ? 2 : v <= unit * 5 ? 5 : 10)
    }
    /// Where a value is, from 0 to 1.
    func place(_ v: Double) -> Float { Float((v - from) / (to - from)) }

    /// A number as short as it can be said without a mistake between ticks: `7,400`, `0.25`, or `12.5K` where all are large.
    public func text(_ v: Double, in l: Locale = Locale()) -> String {
        let largest = max(from.magnitude, to.magnitude)
        for (unit, sign) in [(1e9, "B"), (1e6, "M"), (1e3, "K")] where largest >= unit * (unit == 1e3 ? 10 : 1) {
            return v == 0 ? "0" : l.text(v / unit, digits: Scale.digits(step / unit)) + sign
        }
        return l.text(v, digits: Scale.digits(step))
    }
    /// How many digits after the point a step needs.
    private static func digits(_ step: Double) -> Int {
        var digits = 0, unit = 1.0
        while digits < 6, (step * unit - (step * unit).rounded()).magnitude > 1e-6 * step * unit { unit *= 10; digits += 1 }
        return digits
    }
}
