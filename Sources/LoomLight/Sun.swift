// LoomLight/Sun.swift
// Where the sun is.

import LoomFoundation
import SIMDKit

/// A place on Earth, in degrees. North and east are positive.
public struct Place: Equatable, BitwiseCopyable, Sendable {
    public var latitude: Double, longitude: Double
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }

    /// From "+5230+01322" or "+404251-0740023", as time zones are listed.
    public init?(iso6709 s: some StringProtocol) {
        let b = Array(s.utf8)
        guard let split = b.dropFirst().firstIndex(where: { $0 == 0x2B || $0 == 0x2D }) else { return nil }
        func degrees(_ p: ArraySlice<UInt8>, _ whole: Int) -> Double? {
            let digits = p.dropFirst().map { Int($0) - 48 }
            guard digits.count >= whole + 2, digits.allSatisfy({ (0...9).contains($0) }) else { return nil }
            func number(_ r: Range<Int>) -> Double { r.upperBound <= digits.count ? Double(digits[r].reduce(0) { $0 * 10 + $1 }) : 0 }
            let v = number(0..<whole) + number(whole..<whole + 2) / 60 + number(whole + 2..<whole + 4) / 3600
            return p.first == 0x2D ? -v : v
        }
        guard let a = degrees(b[..<split], 2), let o = degrees(b[split...], 3) else { return nil }
        self.init(latitude: a, longitude: o)
    }
}

/// Where the sun is in the sky, in degrees.
public struct Sun: Equatable, BitwiseCopyable, Sendable {
    /// Above the horizon.
    public var altitude: Double
    /// From north over east.
    public var azimuth: Double
    public init(altitude: Double, azimuth: Double) { self.altitude = altitude; self.azimuth = azimuth }

    /// Good to a hundredth of a degree for this century (Astronomical Almanac, low precision).
    /// - Parameter time: In seconds since the start of 1970, UTC.
    public init(at time: Double, from place: Place) {
        let rad = Double.pi / 180, d = time / 86400 - 10957.5
        let g = (357.529 + 0.98560028 * d) * rad, l = 280.459 + 0.98564736 * d
        let long = (l + 1.915 * Maths.sineAndCosine(g).sine + 0.020 * Maths.sineAndCosine(2 * g).sine) * rad
        let (se, ce) = Maths.sineAndCosine((23.439 - 0.00000036 * d) * rad), (sl, cl) = Maths.sineAndCosine(long)
        let ascension = Maths.angle(y: ce * sl, x: cl) / rad, sinDec = se * sl, cosDec = (1 - sinDec * sinDec).squareRoot()
        // How far the Earth has turned. Whole days are taken out first, which keeps the digits.
        let sidereal = 280.46061837 + 360 * (d - d.rounded(.down)) + 0.98564736629 * d
        let (sh, ch) = Maths.sineAndCosine(((sidereal + place.longitude - ascension) / 360).truncatingRemainder(dividingBy: 1) * 2 * .pi)
        let (sp, cp) = Maths.sineAndCosine(place.latitude * rad)
        let up = sp * sinDec + cp * cosDec * ch
        altitude = Maths.angle(y: up, x: max(1 - up * up, 0).squareRoot()) / rad
        let a = Maths.angle(y: -sh * cosDec, x: sinDec * cp - cosDec * sp * ch) / rad
        azimuth = a < 0 ? a + 360 : a
    }
}
