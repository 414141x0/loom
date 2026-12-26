// Loom/Instance.swift
// What the GPU gets.

/// Something to be painted. 32 bytes, as the shader reads them.
public struct Instance: Equatable, BitwiseCopyable, Sendable {
    public enum Kind: UInt8, BitwiseCopyable, Sendable { case box = 0, gradient, shadow, mask, distance, picture, glass, sky }

    /// 0…3 the frame, 4…5 the colour, 6…7 the other colour, 8…11 the source, 12 the space, 13 kind and detail, 14 the radius, 15 the blur.
    ///
    /// As one vector, so that moving an instance is one addition.
    public typealias Record = SIMD16<UInt16>
    public var record: Record

    /// - Parameters:
    ///   - frame: Left, top, right and bottom in quarters of a pixel, in its space.
    ///   - other: The border of a box, the lower colour of a gradient, the kind of glass and its place among those that run together, or how
    ///     many pixels the distances of a glyph go (the bits of a `Float`).
    ///   - source: Where in the atlas, and how large there.
    ///   - detail: The width of a border in quarters of a pixel, the page of the atlas, or the `GlassFlags`.
    ///   - radius: Of the corners, in quarters of a pixel.
    ///   - blur: How far a shadow is blurred or glass stands out, in quarters of a pixel.
    init(
        _ kind: Kind, _ frame: SIMD4<Int16>, _ color: Color, space: Int, other: UInt32 = 0, source: SIMD4<UInt16> = .zero,
        detail: UInt8 = 0, radius: UInt16 = 0, blur: UInt16 = 0
    ) {
        let f = SIMD4<UInt16>(truncatingIfNeeded: frame), c = color.bits
        record = SIMD16(
            f.x, f.y, f.z, f.w, UInt16(truncatingIfNeeded: c), UInt16(truncatingIfNeeded: c &>> 16), UInt16(truncatingIfNeeded: other), UInt16(truncatingIfNeeded: other &>> 16),
            source.x, source.y, source.z, source.w, UInt16(truncatingIfNeeded: space), UInt16(kind.rawValue) | UInt16(detail) &<< 8, radius, blur)
    }

    public init(record: Record) { self.record = record }
    /// What moves an instance, in quarters of a pixel.
    static func offset(_ d: SIMD2<Int32>) -> Record {
        let x = UInt16(truncatingIfNeeded: d.x), y = UInt16(truncatingIfNeeded: d.y)
        return Record(x, y, x, y, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    /// What the shader has to know of a piece of glass.
    struct GlassFlags: OptionSet {
        let rawValue: UInt8
        static let floats = GlassFlags(rawValue: 1), isLit = GlassFlags(rawValue: 2), isDown = GlassFlags(rawValue: 4), isHollow = GlassFlags(rawValue: 8)
    }

    public var frame: SIMD4<Int16> { SIMD4(truncatingIfNeeded: record.lowHalf.lowHalf) }
    public var color: Color { Color(bits: UInt32(record[4]) | UInt32(record[5]) &<< 16) }
    public var space: Int { Int(record[12]) }
    public var kind: Kind { Kind(rawValue: UInt8(truncatingIfNeeded: record[13])) ?? .box }
}

/// Where the instances of a space are on the screen.
public struct SpaceRecord: Equatable, BitwiseCopyable, Sendable {
    /// Added after scaling, in pixels.
    public var offset = SIMD2<Float>(0, 0)
    public var scale: Float = 1, opacity: Float = 1
    /// Left, top, right and bottom in pixels of the screen. Nothing is painted outside.
    public var clip = SIMD4<Float>(-1e6, -1e6, 1e6, 1e6)
    /// The radius of the clip's corners.
    public var radius: Float = 0
    /// Which picture floating glass in it looks through, from 1. 0 looks at what is really behind.
    public var frost: Float = 0

    init() {}

    /// 48 bytes, as the shader reads them.
    public typealias Words = InlineArray<3, SIMD4<Float>>
    public var words: Words { [SIMD4(offset.x, offset.y, scale, opacity), clip, SIMD4(radius, frost, 0, 0)] }
}
