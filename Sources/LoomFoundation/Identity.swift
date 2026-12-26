// LoomFoundation/Identity.swift
// Numbers that tell things apart.

/// A number made from others, such as the place of a call and the item of a loop it was made for.
///
/// Two that were made from the same values are the same. Two that weren't are the same about once in 2⁶⁴ times.
@frozen public struct Identity: Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt64
    @inlinable public init(rawValue: UInt64) { self.rawValue = rawValue }
    /// Where everything begins.
    public static let root = Identity(rawValue: 0)

    @inlinable public init(_ value: some Hashable) { rawValue = UInt64(truncatingIfNeeded: value.hashValue) }

    /// The identity of something within this.
    @inlinable @inline(__always)
    public func adding(_ other: UInt64) -> Identity {
        var x = (rawValue ^ other) &* 0x9E37_79B9_7F4A_7C15
        x ^= x &>> 32
        return Identity(rawValue: x &* 0xD6E8_FEB8_6659_FD93 | 1)
    }
    @inlinable public func adding(_ value: some Hashable) -> Identity { adding(Identity(value).rawValue) }
    /// The identity of what is made by a call in the source.
    @inlinable @inline(__always)
    public func adding(line: UInt32, column: UInt32) -> Identity { adding(UInt64(line) &<< 20 | UInt64(column)) }
}
