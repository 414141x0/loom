import FontLayout
import FontSystem
import Loom
import LoomFlow
import Testing

func fonts(_ t: Typeface) -> FontCascade {
    guard let c = SystemFonts.shared.cascade(t.family == .monospaced ? ["Menlo"] : ["Helvetica Neue"], FontQuery(weight: Float(t.weight), isItalic: t.isItalic)) else { fatalError("no fonts") }
    return c
}

/// The same numbers each time.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state &* 0x2545_F491_4F6C_DD1D }
}

/// `#expect` for conditions with an interface in them, which can't be copied into the macro's records.
func check(_ isRight: Bool, _ comment: Comment? = nil, at: SourceLocation = #_sourceLocation) { #expect(isRight, comment, sourceLocation: at) }
