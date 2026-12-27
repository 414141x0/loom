// LoomLight/Sheet.swift
// What light does in a sheet of coloured glass.

public import ColorKit
import SIMDKit

/// What a sheet of a material does with light.
public struct Sheet: Equatable, BitwiseCopyable, Sendable {
    /// How much gets through, and how much comes back to where it came from.
    public var transmission: Spectrum, reflection: Spectrum

    /// - Parameter pigment: All that is in the sheet, through its whole thickness.
    ///
    /// The shader has the same in `sheet`.
    public init(_ pigment: Pigment) {
        let k = pointwiseMax(pigment.absorption.bands, SIMD8(repeating: 0)), s = max(pigment.scattering, 0)
        let a = k + s, b = pointwiseMax((k * (k + 2 * s)).squareRoot(), SIMD8(repeating: 1e-3))
        // Divided by the largest term, so that nothing overflows in a thick sheet.
        let x = (b * -1.4426950408889634).exp2(), e = x * x, whole = a * (1 - e) + b * (1 + e)
        transmission = Spectrum(2 * x * b / whole)
        reflection = Spectrum(s * (1 - e) / whole)
    }

    /// What is seen in front of it.
    /// - Parameters:
    ///   - light: What comes from behind.
    ///   - ambient: What falls on it from this side.
    public func seen(over light: Spectrum, in ambient: Spectrum) -> Spectrum { transmission * light + reflection * ambient }
}
