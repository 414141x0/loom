// Loom/Animation.swift
// Motion that is a function of time.

import LoomFoundation
public import Timing
import SIMDKit

/// How something gets to where it belongs.
///
/// Prefer springs: they go on from where they are, with the speed they have, so that a person can change their mind at any time.
public struct Animation: Hashable, BitwiseCopyable, Sendable {
    enum Curve: Hashable, BitwiseCopyable { case none, spring(damping: Float), timed(UnitCurve), wave, steady
        /// It stays where it is, because a finger holds it.
        case held
    }
    var curve: Curve, duration: Float, wait: Float = 0

    /// - Parameters:
    ///   - duration: About how long it seems to take, in seconds.
    ///   - bounce: How far it goes beyond, from 0, which is not at all, to 1.
    public static func spring(duration: Double = 0.5, bounce: Double = 0) -> Animation {
        Animation(curve: .spring(damping: Float(Spring(duration: 1, bounce: bounce).dampingRatio)), duration: Float(max(duration, 0.01)))
    }
    /// Springs that don't bounce, that bounce a little, and that do.
    public static func smooth(duration: Double = 0.5, extraBounce: Double = 0) -> Animation { spring(duration: duration, bounce: extraBounce) }
    public static func snappy(duration: Double = 0.5, extraBounce: Double = 0) -> Animation { spring(duration: duration, bounce: 0.15 + extraBounce) }
    public static func bouncy(duration: Double = 0.5, extraBounce: Double = 0) -> Animation { spring(duration: duration, bounce: 0.3 + extraBounce) }
    public static let smooth = spring(), snappy = spring(bounce: 0.15), bouncy = spring(bounce: 0.3)
    /// For what answers to a click or a key: it is over before anybody waits for it.
    public static let quick = spring(duration: 0.24)

    /// In a time that is known. Nobody can change their mind on the way without a jerk, so this is for what fades, fills up or is drawn.
    public static func timingCurve(_ curve: UnitCurve, duration: Double = 0.35) -> Animation { Animation(curve: .timed(curve), duration: Float(max(duration, 0.001))) }
    /// Always as fast. For what fills up while something is held or loaded, not for what moves.
    public static func linear(duration: Double = 0.35) -> Animation { timingCurve(.linear, duration: duration) }
    public static func easeIn(duration: Double = 0.35) -> Animation { timingCurve(.easeIn, duration: duration) }
    public static func easeOut(duration: Double = 0.35) -> Animation { timingCurve(.easeOut, duration: duration) }
    /// Starts and ends gently.
    public static func easeInOut(duration: Double = 0.35) -> Animation { timingCurve(.easeInOut, duration: duration) }
    /// At once.
    public static let none = Animation(curve: .none, duration: 1)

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
    var start: Double, value: Float, speed: Float, duration: Float, curve: Animation.Curve

    /// Nothing moves.
    static let none = Motion(start: 0, value: 0, speed: 0, duration: 1, curve: .none)
    var isNone: Bool { curve == .none }

    private init(start: Double, value: Float, speed: Float, duration: Float, curve: Animation.Curve) {
        self.start = start; self.value = value; self.speed = speed; self.duration = duration; self.curve = curve
    }
    init(holding value: Float, at time: Double) { self.init(start: time, value: value, speed: 0, duration: 1, curve: .held) }
    /// - Parameter speed: How fast it goes at the beginning, a second. Only springs can start with one.
    init(_ a: Animation, from value: Float, speed: Float = 0, at time: Double) {
        self.init(start: time + Double(a.wait), value: value, speed: speed, duration: a.duration, curve: a.curve)
    }

    /// Place and speed at a time.
    func at(_ time: Double) -> (value: Float, speed: Float) {
        let t = max(time - start, 0), d = Double(duration), share = min(t / d, 1), v = Double(value)
        switch curve {
        case .none: return (0, 0)
        case .held: return (value, 0)
        case .timed(let c): return (Float(v * (1 - c.value(at: share))), share < 1 ? Float(-v / d * c.velocity(at: share)) : 0)
        case .wave: return (Float(v * Maths.sineAndCosine((t / d).truncatingRemainder(dividingBy: 1) * 2 * .pi).cosine), 0)
        case .steady: return (Float(v * (t / d).truncatingRemainder(dividingBy: 1)), 0)
        case .spring(let z):
            let w = 2 * Double.pi / d, now = Spring(stiffness: w * w, damping: 2 * w * Double(z)).displacement(from: v, velocity: Double(speed), time: t)
            return (Float(now.value), Float(now.velocity))
        }
    }
    /// Whether nobody sees any more that it moves.
    /// - Parameter limit: How far from 0 is as good as there.
    func isDone(_ time: Double, within limit: Float) -> Bool {
        switch curve {
        case .none, .held: return true
        case .wave, .steady: return false
        case .timed: return time >= start + Double(duration)
        case .spring: if time < start { return false }; let v = at(time); return v.value.magnitude < limit && v.speed.magnitude < limit * 20
        }
    }

    /// Stays where it is.
    mutating func stop(at time: Double) {
        if curve != .none { self = Motion(holding: at(time).value, at: time) }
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
