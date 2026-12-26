// LoomLight/Sky.swift
// What the air makes of the sun.

import LoomFoundation

/// Sunlight that is thrown about by air, haze and ozone, on the way to somebody on the ground.
struct Atmosphere {
    // In kilometres, and per kilometre at sea level.
    static let ground = 6371.0, top = 6431.0
    /// Air scatters short waves most, by the fourth power.
    static let air: SIMD8<Float> = { let q = 550 / Spectrum.wavelengths; return 0.01162 * q * q * q * q }()
    /// Ozone swallows orange. Without it, the sky after sunset would be yellow and not blue.
    static let ozone = SIMD8<Float>(0.00007, 0.00045, 0.00085, 0.0019, 0.0025, 0.0030, 0.0031, 0.0019)
    static let haze: Float = 0.0022
    /// The sun above the air, relative to daylight.
    static let sun = SIMD8<Float>(0.921, 0.898, 0.955, 0.965, 1.016, 1.071, 1.07, 1.104)

    /// How much there is of each at a height.
    static func density(_ h: Double) -> SIMD3<Float> {
        SIMD3(Float(exponential(-max(h, 0) / 8)), Float(exponential(-max(h, 0) / 1.2)), Float(max(1 - (h - 25).magnitude / 15, 0)))
    }
    /// How far it is to a sphere from inside.
    static func distance(_ r: Double, _ mu: Double, to sphere: Double) -> Double {
        -r * mu + max(r * r * (mu * mu - 1) + sphere * sphere, 0).squareRoot()
    }
    static func loss(_ amount: SIMD3<Float>) -> SIMD8<Float> { exponential(-(air * amount.x + ozone * amount.z + haze * 1.1 * amount.y)) }

    /// What is left of sunlight at a place. The Earth is in the way when the sun is low.
    static func sunlight(_ r: Double, _ mu: Double) -> SIMD8<Float> {
        // The rim of the Earth is not sharp: light bends, and the sun is wide.
        let low = r * (1 - mu * mu).squareRoot() - ground, shade = mu < 0 ? Float(smooth(-14, 10, low)) : 1
        if shade == 0 { return .zero }
        let far = distance(r, mu, to: top), n = 8
        var sum = SIMD3<Float>.zero
        for i in 0..<n {
            // Closer together where it is dense.
            let a = Double(i) / Double(n), b = Double(i + 1) / Double(n), t = far * (a * a + b * b) / 2, h = (r * r + t * t + 2 * r * mu * t).squareRoot() - ground
            sum += density(h) * Float(far * (b * b - a * a))
        }
        return loss(sum) * shade * sun
    }

    /// What comes from a direction. `up`: the sine of its height, `turn`: the cosine of the angle to the sun around the horizon.
    static func radiance(up: Double, turn: Double, sunUp: Double) -> SIMD8<Float> {
        let r = ground + 0.2, side = max(1 - up * up, 0).squareRoot(), sunSide = max(1 - sunUp * sunUp, 0).squareRoot()
        let cosine = Float(up * sunUp + side * sunSide * turn), far = distance(r, up, to: top), n = 20
        let fromAir = 0.0597 * (1 + cosine * cosine), g: Float = 0.7, k = 1 + g * g - 2 * g * cosine, fromHaze = 0.0796 * (1 - g * g) / (k * k.squareRoot())
        var sum = SIMD8<Float>.zero, passed = SIMD3<Float>.zero
        for i in 0..<n {
            let a = Double(i) / Double(n), b = Double(i + 1) / Double(n), t = far * (a * a + b * b) / 2, step = Float(far * (b * b - a * a))
            let q = (r * r + t * t + 2 * r * up * t).squareRoot(), d = density(q - ground)
            // The angle of the sun is another one there: the Earth is round.
            let mu = (r * sunUp + t * Double(cosine)) / q
            let light = sunlight(q, min(max(mu, -1), 1)), way = loss(passed + d * step / 2)
            // Light that was scattered before comes from everywhere. A tenth is about right, and it is what fills shadows.
            sum += way * step * (light * (air * d.x * (fromAir + 0.012) + haze * d.y * (fromHaze + 0.004)))
            passed += d * step
        }
        return sum
    }
}

/// Light at a place and a time: the sky that an interface is laid over, and what falls on it.
///
/// There is no light and no dark mode. There is the hour.
public struct Daylight: Equatable, Sendable {
    public static let columns = 5, rows = 14
    public let sun: Sun
    /// Whether dark ink is read on what lies in this light. It changes over twice a day.
    public let isDay: Bool
    /// The sky from the top left, row by row, in linear sRGB.
    public let sky: [SIMD3<Float>]
    /// What falls on the front of things.
    public let ambient: Spectrum
    /// The colour of the sun itself, and how much it can do: 0 at night.
    public let glow: SIMD3<Float>
    /// Where the sun is: 0…1 from left to right and from the top down. It may be outside.
    public let spot: SIMD2<Float>
    /// Where light comes from on the screen, as a direction to it.
    public let direction: SIMD2<Float>

    /// How bright what is behind texts may be: at least by day, at most by night. In between, neither ink could be read well.
    public static let leastByDay: Float = 0.4, mostByNight: Float = 0.104

    /// At an hour of a place. Its sky is over the south on the northern half of the Earth: the sun rises at the left and sets at the right.
    /// - Parameter time: In seconds since the start of 1970, UTC.
    public init(at time: Double, from place: Place) { self.init(sun: Sun(at: time, from: place), facesNorth: place.latitude < 0) }

    public init(sun: Sun, facesNorth: Bool = false) {
        self.sun = sun
        let rad = Double.pi / 180, sunUp = sineAndCosine(sun.altitude * rad).sine
        // The window looks at the half of the horizon where the sun passes. In summer it rises behind it, and stays at the side.
        var across = (facesNorth ? (540 - sun.azimuth).truncatingRemainder(dividingBy: 360) : sun.azimuth) - 180
        if sun.altitude < -8 { across = min(max(across, -110), 110) }
        across = min(max(across, -80), 80)
        spot = SIMD2(Float(0.5 + across / 200), Float(1 - sun.altitude / 62))
        isDay = sun.altitude > 1
        var all: [SIMD8<Float>] = []
        for y in 0..<Self.rows {
            // The horizon is just above the lower edge, and most happens near it.
            let v = 1 - Double(y) / Double(Self.rows - 1), up = sineAndCosine((0.6 + 66 * v * (0.45 + 0.55 * v)) * rad).sine
            for x in 0..<Self.columns {
                let turn = sineAndCosine(((Double(x) / Double(Self.columns - 1) - 0.5) * 170 - across * 0.85) * rad).cosine
                all.append(Atmosphere.radiance(up: up, turn: turn, sunUp: sunUp))
            }
        }
        // Eyes and cameras adapt. How much is a matter of taste: these keep night dark and noon mild.
        let bright = along([(-18, 0.008), (-12, 0.014), (-7, 0.03), (-3, 0.055), (1, 0.078), (1.001, 0.46), (12, 0.52), (30, 0.56), (60, 0.58)], sun.altitude)
        let mean = max(all.reduce(0) { $0 + Spectrum($1).luminance } / Float(all.count), 1e-12)
        let isDay = isDay
        // The last light is far below what an eye makes colours of. A night sky has some blue of its own.
        let night = Float(smooth(-4, -12, sun.altitude))
        // Eyes see the colour of a wide sky stronger than that of a small screen, and that of an evening most of all.
        let vivid = Float(along([(-18, 1.45), (-8, 1.6), (1, 2.1), (1.001, 1.9), (12, 1.35), (30, 1.3)], sun.altitude))
        let dusk = Float(smooth(-13, -5, sun.altitude))
        sky = all.indices.map { i in
            let low = Float(i / Self.columns) / Float(Self.rows - 1)
            var c = Spectrum(all[i]).linear / mean * Float(bright)
            c = c * (1 - night) + SIMD3(0.004, 0.0062, 0.017) * ((0.6 + 2.2 * low * low) * night)
            // Dim yellow would look green. An evening is rather purple.
            if !isDay { c *= 1 + SIMD3(0.12, -0.2, 0.1) * dusk }
            return Self.fit(c, isDay: isDay, vivid: vivid)
        }
        // Everything together, washed out by all that is white around.
        let seen = sky.reduce(.zero, +) / Float(sky.count), whole = Spectrum(linear: seen / max(luminance(seen), 1e-6))
        let w = Float(along([(-18, 0.55), (-9, 0.7), (0, 0.65), (4, 0.5), (10, 0.65), (30, 0.8)], sun.altitude))
        let level = Float(along([(-18, 0.55), (-9, 0.42), (1, 0.42), (1.001, 0.86), (12, 0.93), (30, 0.97)], sun.altitude))
        ambient = Spectrum(pointwiseMax(whole.bands * (1 - w) + w, SIMD8(repeating: 0.2))) * level
        let ray = Atmosphere.sunlight(Atmosphere.ground + 0.2, sineAndCosine(max(sun.altitude, -1) * rad).sine), most = max(ray.max(), 1e-9)
        glow = pointwiseMax(Spectrum(ray / most).linear, .zero) * Float(smooth(-9, 3, sun.altitude))
        // By night there is a moon, up on the left.
        let to = SIMD2<Float>(Float(across / 60), Float(-0.45 - sun.altitude.magnitude / 60)), moon = SIMD2<Float>(-0.45, -0.9)
        let k = Float(smooth(-6, 0, sun.altitude)), d = to * k + moon * (1 - k)
        direction = d / (d * d).sum().squareRoot()
    }

    /// Brings a colour of the sky into what a screen can show, and to where the ink of the hour can be read.
    static func fit(_ c: SIMD3<Float>, isDay: Bool, vivid: Float) -> SIMD3<Float> {
        var y = max(luminance(c), 1e-5), c = c
        // A soft knee, so that the sky keeps its shape near the limit.
        let to = isDay ? max(leastByDay, y) : y < mostByNight / 2 ? y : mostByNight - mostByNight * mostByNight / 4 / y
        c *= to / y
        y = to
        if isDay, y > 0.82 { c *= 0.82 / y; y = 0.82 }
        c = y + (c - y) * vivid
        // Colours that are too strong move to the grey of the same brightness, just far enough.
        let least = c.min(), most = c.max()
        var k: Float = 1
        if least < 0 { k = min(k, y / (y - least)) }
        if most > 1 { k = min(k, (1 - y) / (most - y)) }
        return y + (c - y) * k
    }
}
