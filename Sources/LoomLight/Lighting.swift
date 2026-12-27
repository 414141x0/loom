// LoomLight/Lighting.swift
// The light in which an interface is seen.

public import ColorKit
import LoomFoundation

/// The light that falls on an interface, and what it lies on.
///
/// There are three to choose from: ``light``, ``dark``, and that of the sky at an hour, ``init(_:)``. Everything else follows: how glass
/// shines, where shadows fall, and which ink is read.
public struct Lighting: Equatable, Sendable {
    /// Whether it is so dark that light ink is read.
    public let isDark: Bool
    /// What everything lies on, in linear sRGB.
    public let canvas: SIMD3<Float>
    /// What falls on the front of things from everywhere.
    public let ambient: Spectrum
    /// The colour of the lamp or the sun, and how much it can do.
    public let glow: SIMD3<Float>
    /// Where light comes from on the screen, as a direction to it.
    public let direction: SIMD2<Float>

    /// How bright what is behind texts may be: at least in the light, at most in the dark. In between, neither ink could be read well.
    public static let leastInLight: Float = 0.4, mostInDark: Float = 0.104

    init(isDark: Bool, canvas: SIMD3<Float>, ambient: Spectrum, glow: SIMD3<Float>, direction: SIMD2<Float>) {
        self.isDark = isDark; self.canvas = canvas; self.ambient = ambient; self.glow = glow; self.direction = direction
    }

    /// A desk by a window: paper that isn't quite white, and light from the upper left.
    public static let light = Lighting(
        isDark: false, canvas: SIMD3(0.888, 0.888, 0.905), ambient: Spectrum(repeating: 0.95), glow: SIMD3(1, 0.97, 0.92), direction: SIMD2(-0.36, -0.933))
    /// The same desk at night, with a lamp.
    public static let dark = Lighting(
        isDark: true, canvas: SIMD3(0.0086, 0.0091, 0.0116), ambient: Spectrum(repeating: 0.42), glow: SIMD3(0.5, 0.48, 0.45), direction: SIMD2(-0.36, -0.933))

    /// The light of a sky. What everything lies on has a little of its colour, as a white wall has in the evening.
    public init(_ d: Daylight) {
        let mean = d.sky.reduce(.zero, +) / Float(d.sky.count), base: Lighting = d.isDay ? .light : .dark
        let tint = mean / max(luminance(mean), 1e-5), level = luminance(base.canvas), share: Float = d.isDay ? 0.22 : 0.4
        self.init(
            isDark: !d.isDay, canvas: pointwiseMin(tint * (level * share) + base.canvas * (1 - share), SIMD3(repeating: 1)),
            ambient: d.ambient, glow: d.glow, direction: d.direction)
    }
}

/// Which light an interface is seen in.
public enum Appearance: UInt8, Hashable, Sendable, CaseIterable {
    /// What the person has chosen for the whole system.
    case system
    case light, dark
    /// That of the sky, now and here.
    case adaptive
}

/// How bright a colour in linear sRGB is.
public func luminance(_ c: SIMD3<Float>) -> Float { (c * SIMD3(0.2126, 0.7152, 0.0722)).sum() }
/// How well one is seen on the other, as WCAG has it: from 1 to 21. Texts need 4.5.
public func contrast(_ a: Float, _ b: Float) -> Float { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
