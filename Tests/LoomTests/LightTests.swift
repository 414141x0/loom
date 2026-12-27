import ColorKit
import Loom
import LoomFoundation
import LoomLight
import Testing

/// How far apart two colours look, times 100 (OKLab). Under 2, nobody sees it.
func apart(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    func lab(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let c = pointwiseMin(pointwiseMax(c, .zero), .one)
        func root(_ v: Float) -> Float { var x: Float = 0.5; for _ in 0..<30 { x = x - (x * x * x - v) / max(3 * x * x, 1e-9) }; return x }
        let l = root((c * SIMD3(0.41222147, 0.53633254, 0.05144599)).sum()), m = root((c * SIMD3(0.2119035, 0.68069955, 0.10739696)).sum()), s = root((c * SIMD3(0.08830246, 0.28171884, 0.6299787)).sum())
        return SIMD3(0.21045426 * l + 0.7936178 * m - 0.00407205 * s, 1.9779985 * l - 2.4285922 * m + 0.4505937 * s, 0.02590404 * l + 0.78277177 * m - 0.80867577 * s)
    }
    let d = lab(a) - lab(b)
    return (d * d).sum().squareRoot() * 100
}
func hex(_ v: UInt32) -> SIMD3<Float> { SIMD3(ColorCurve.sRGB.light(Float(v >> 16 & 255) / 255), ColorCurve.sRGB.light(Float(v >> 8 & 255) / 255), ColorCurve.sRGB.light(Float(v & 255) / 255)) }

@Suite struct LightTests {
    @Test func `a colour becomes a spectrum and comes back`() {
        var d = Dice(5)
        for _ in 0..<200 {
            let c = SIMD3<Float>.random(in: 0...1, using: &d)
            #expect(apart(Spectrum(linear: c).linear, c) < 0.05)
            #expect(apart(Pigment(masstone: c).masstone.linear, c * 0.94 + 0.025) < 0.3)
        }
        #expect(Spectrum(linear: SIMD3(1, 1, 1)).bands.min() > 0.999)
    }

    @Test func `blue and yellow make green, not grey`() {
        let blue = Pigment(masstone: hex(0x0B3BB5)), yellow = Pigment(masstone: hex(0xFCD200))
        let m = Pigment.mix([(blue, 0.15), (yellow, 0.85)]).masstone.linear
        #expect(m.y > 1.7 * m.x && m.y > 1.7 * m.z, "\(m)")
        // The same mixed as light is close to grey.
        let l = hex(0x0B3BB5) * 0.15 + hex(0xFCD200) * 0.85
        #expect(l.x > l.y)
    }

    @Test func `sheets behave as glass does`() {
        let clear = Sheet(Pigment(absorption: Spectrum(repeating: 0), scattering: 0)), day = Spectrum(repeating: 1)
        #expect(clear.transmission.bands.min() > 0.99 && clear.reflection.bands.max() < 0.01)
        var last: Float = 2
        for s: Float in [0, 0.1, 0.5, 2, 50] {
            let sheet = Sheet(Pigment(absorption: Spectrum(repeating: 0.2), scattering: s))
            // Nothing is made out of nothing, and more frost lets less through.
            #expect((sheet.transmission + sheet.reflection).bands.max() <= 1.0001 && sheet.transmission.bands[0] < last)
            last = sheet.transmission.bands[0]
        }
        // A thick one has its own colour, whatever is behind it.
        var thick = Pigment(masstone: hex(0x2A8F5A)); let own = thick.masstone.linear
        thick.absorption = thick.absorption * 40; thick.scattering *= 40
        #expect(apart(Sheet(thick).seen(over: day, in: day).linear, own) < 0.5 && apart(Sheet(thick).seen(over: Spectrum(repeating: 0), in: day).linear, own) < 0.5)
        // Two sheets let through what both do, in any order.
        let a = Sheet(Pigment(absorption: Pigment(masstone: hex(0x30A0E0)).absorption, scattering: 0)), b = Sheet(Pigment(absorption: Pigment(masstone: hex(0xF0D030)).absorption, scattering: 0))
        #expect(apart(b.seen(over: a.seen(over: day, in: day), in: day).linear, a.seen(over: b.seen(over: day, in: day), in: day).linear) < 0.1)
    }

    @Test func `the sun is where it was`() {
        // Berlin on 21 June 2024: it is highest at 13:08, 60.9 degrees, and sets at 21:33 (summer time).
        let berlin = Place(iso6709: "+5230+01322")!, noon = 1_718_968_080.0
        #expect((Sun(at: noon, from: berlin).altitude - 60.93).magnitude < 0.1 && (Sun(at: noon, from: berlin).azimuth - 180).magnitude < 1.5)
        #expect((Sun(at: noon + 8 * 3600 + 25 * 60, from: berlin).altitude + 0.83).magnitude < 0.3)
        // On the equator at the start of spring, it is right above at noon and sets in the west.
        let equator = Place(latitude: 0, longitude: 0), spring = 1_710_936_000.0 + 7.5 * 60
        #expect(Sun(at: spring, from: equator).altitude > 89 && (Sun(at: spring + 6 * 3600, from: equator).azimuth - 270).magnitude < 1)
        #expect(Place(iso6709: "+404251-0740023")!.longitude < -74)
    }

    /// Whatever the hour, the sky is one that a screen can show, and what everything lies on in its light can be written on.
    @Test func `every hour has a light one can write in`() {
        for tenth in -400...900 {
            let d = Daylight(sun: Sun(altitude: Double(tenth) / 10, azimuth: Double(tenth % 180) + 90)), l = Lighting(d)
            #expect(d.sky.allSatisfy { $0.min() >= -0.001 && $0.max() <= 1.001 }, "\(tenth)")
            #expect(l.canvas.min() >= 0 && l.canvas.max() <= 1 && contrast(luminance(l.canvas), l.isDark ? 0.9 : 0.012) >= 12, "\(tenth)")
        }
    }

    @Test func `skies have the colours they have`() {
        func sky(_ altitude: Double, _ azimuth: Double) -> (top: SIMD3<Float>, low: SIMD3<Float>) {
            let d = Daylight(sun: Sun(altitude: altitude, azimuth: azimuth)); return (d.sky[2], d.sky[(Daylight.rows - 2) * Daylight.columns + 4])
        }
        let noon = sky(50, 180), dusk = sky(-1, 265), blueHour = sky(-6, 280)
        #expect(noon.top.z > 1.5 * noon.top.x)
        #expect(dusk.low.x > 2 * dusk.low.z)
        #expect(blueHour.top.z > 1.5 * blueHour.top.x)
    }
}

@Test func `a colour can come from any space`() {
    #expect(Color(css: "#ff8800") == Color(0xFF8800) && Color(css: "nothing") == nil && Color(ColorValue(.oklch, 0.7, 0.15, 30)).value.isInside(.sRGB))
    // Blue and yellow meet in a colour that is as light as it should be, and not in a dark grey.
    let m = Color(0x0000FF).mixed(with: Color(0xFFFF00), by: 0.5).value.converted(to: .oklab).numbers
    #expect(abs(m.x - 0.71) < 0.02)
}
