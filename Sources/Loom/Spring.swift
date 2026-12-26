// Loom/Spring.swift
// Motion that is a function of time.

import LoomFoundation

/// How something gets to where it belongs.
public struct Spring: Equatable, BitwiseCopyable, Sendable {
    /// About how long it takes, in seconds.
    public var response: Double
    /// 1 doesn't go too far. Less than 1 swings.
    public var damping: Double
    public init(response: Double, damping: Double = 1) { self.response = max(response, 0.01); self.damping = min(max(damping, 0.05), 1) }
    public static let smooth = Spring(response: 0.35), quick = Spring(response: 0.2), bouncy = Spring(response: 0.4, damping: 0.7)
}

/// A value on its way to 0. Where it is at a time is computed, not simulated: frames that are late or missing change nothing.
struct Motion: BitwiseCopyable {
    var spring: Spring
    var start: Double
    var value: Double, speed: Double

    /// Place and speed at a time.
    func at(_ time: Double) -> (value: Double, speed: Double) {
        let t = max(time - start, 0), w = 2 * Double.pi / spring.response, z = spring.damping
        if z >= 1 {
            let c = speed + w * value, e = exponential(-w * t)
            return ((value + c * t) * e, (c - w * (value + c * t)) * e)
        }
        let d = w * (1 - z * z).squareRoot(), e = exponential(-z * w * t)
        let b = (speed + z * w * value) / d, (s, c) = sineAndCosine(d * t)
        let v = e * (value * c + b * s)
        return (v, e * (d * (b * c - value * s)) - z * w * v)
    }
    func isDone(_ time: Double, within limit: Double) -> Bool {
        let v = at(time); return v.value.magnitude < limit && v.speed.magnitude < limit * 20
    }

    /// Goes on from where a motion is now with the same speed, `by` further away. Without one, it starts from rest.
    static func onward(_ now: Motion?, _ spring: Spring, by: Double, at time: Double) -> Motion {
        let v = now?.at(time) ?? (value: 0, speed: 0)
        return Motion(spring: now?.spring ?? spring, start: time, value: v.value + by, speed: v.speed)
    }
}
