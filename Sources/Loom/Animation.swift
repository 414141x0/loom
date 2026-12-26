// Loom/Animation.swift
// Motion that is a function of time.

import LoomFoundation

/// How something gets to where it belongs.
///
/// Prefer springs: they go on from where they are, with the speed they have, so that a person can change their mind at any time.
public struct Animation: Hashable, BitwiseCopyable, Sendable {
    enum Curve: UInt8, BitwiseCopyable { case none, spring, linear, eased, wave, steady }
    var curve: Curve, duration: Float, damping: Float = 1, wait: Float = 0

    /// - Parameters:
    ///   - duration: About how long it takes, in seconds.
    ///   - bounce: How far it goes beyond, from 0, which is not at all, to 1.
    public static func spring(duration: Double = 0.35, bounce: Double = 0) -> Animation {
        Animation(curve: .spring, duration: Float(max(duration, 0.01)), damping: Float(min(max(1 - bounce, 0.05), 1)))
    }
    /// Always as fast. For what fills up while something is held or loaded, not for what moves.
    public static func linear(duration: Double) -> Animation { Animation(curve: .linear, duration: Float(max(duration, 0.001))) }
    /// Starts and ends gently.
    public static func easeInOut(duration: Double) -> Animation { Animation(curve: .eased, duration: Float(max(duration, 0.001))) }
    /// At once.
    public static let none = Animation(curve: .none, duration: 1)
    public static let smooth = spring(), snappy = spring(duration: 0.2), bouncy = spring(duration: 0.4, bounce: 0.3)

    /// Lets it begin later, so that several don't all move at once.
    public func delay(_ seconds: Double) -> Animation { var a = self; a.wait += Float(max(seconds, 0)); return a }

    /// To and fro, for as long as it is there.
    static func wave(_ period: Float) -> Animation { Animation(curve: .wave, duration: period) }
    /// Round and round.
    static func steady(_ period: Float) -> Animation { Animation(curve: .steady, duration: period) }
}

/// A value on its way to 0. Where it is at a time is computed, not simulated: frames that are late or missing change nothing, and any
/// thread can ask.
struct Motion: Equatable, BitwiseCopyable, Sendable {
    var start: Double, value: Float, speed: Float, duration: Float, damping: Float, curve: Animation.Curve

    /// Nothing moves.
    static let none = Motion(start: 0, value: 0, speed: 0, duration: 1, damping: 1, curve: .none)
    var isNone: Bool { curve == .none }

    private init(start: Double, value: Float, speed: Float, duration: Float, damping: Float, curve: Animation.Curve) {
        self.start = start; self.value = value; self.speed = speed; self.duration = duration; self.damping = damping; self.curve = curve
    }
    /// - Parameter speed: How fast it goes at the beginning, a second. Only springs can start with one.
    init(_ a: Animation, from value: Float, speed: Float = 0, at time: Double) {
        self.init(start: time + Double(a.wait), value: value, speed: speed, duration: a.duration, damping: a.damping, curve: a.curve)
    }

    /// Place and speed at a time.
    func at(_ time: Double) -> (value: Float, speed: Float) {
        let t = max(time - start, 0), d = Double(duration), share = min(t / d, 1), v = Double(value)
        switch curve {
        case .none: return (0, 0)
        case .linear: return (Float(v * (1 - share)), share < 1 ? Float(-v / d) : 0)
        case .eased: return (Float(v * (1 - smooth(0, 1, share))), 0)
        case .wave: return (Float(v * sineAndCosine((t / d).truncatingRemainder(dividingBy: 1) * 2 * .pi).cosine), 0)
        case .steady: return (Float(v * (t / d).truncatingRemainder(dividingBy: 1)), 0)
        case .spring:
            let w = 2 * Double.pi / d, z = Double(damping), speed = Double(speed)
            if z >= 1 {
                let c = speed + w * v, e = exponential(-w * t)
                return (Float((v + c * t) * e), Float((c - w * (v + c * t)) * e))
            }
            let f = w * (1 - z * z).squareRoot(), e = exponential(-z * w * t), b = (speed + z * w * v) / f, (s, c) = sineAndCosine(f * t)
            let now = e * (v * c + b * s)
            return (Float(now), Float(e * (f * (b * c - v * s)) - z * w * now))
        }
    }
    /// Whether nobody sees any more that it moves.
    /// - Parameter limit: How far from 0 is as good as there.
    func isDone(_ time: Double, within limit: Float) -> Bool {
        switch curve {
        case .none: return true
        case .wave, .steady: return false
        case .linear, .eased: return time >= start + Double(duration)
        case .spring: if time < start { return false }; let v = at(time); return v.value.magnitude < limit && v.speed.magnitude < limit * 20
        }
    }

    /// Goes on from where it is now, `by` further away. A spring keeps its speed.
    func onward(_ a: Animation, by: Float, at time: Double) -> Motion {
        let v = at(time); return Motion(a, from: v.value + by, speed: v.speed, at: time)
    }
    /// The same, after a push.
    func kicked(_ a: Animation, speed: Float, at time: Double) -> Motion {
        let v = at(time); return Motion(a, from: v.value, speed: v.speed + speed, at: time)
    }
}
