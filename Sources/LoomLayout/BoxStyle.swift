// LoomLayout/BoxStyle.swift
// What a box asks for.

/// How wide or high a box wants to be.
public struct Length: Equatable, BitwiseCopyable, Sendable {
    enum Kind: UInt8, BitwiseCopyable { case fit, fill, points, part }
    var kind: Kind
    var value: Float

    /// As its content needs. It gives way when there isn't enough room.
    public static let fit = Length(kind: .fit, value: 0)
    /// What the others leave.
    public static let fill = Length(kind: .fill, value: 1)
    public var isFill: Bool { kind == .fill }
    /// What the others leave, shared by weight.
    public static func fill(_ weight: Float) -> Length { Length(kind: .fill, value: max(weight, 0)) }
    public static func points(_ v: Float) -> Length { Length(kind: .points, value: v) }
    /// A part of the room inside of the parent: 0.5 is half of it.
    public static func part(_ v: Float) -> Length { Length(kind: .part, value: v) }
}

/// How a box puts its children.
public enum Arrangement: UInt8, BitwiseCopyable, Sendable {
    /// One after another along the line of reading.
    case row
    /// One below the other.
    case column
    /// One over the other.
    case stack
    /// Along the line of reading, and on the next line where there is no room.
    case flow
    /// In columns of the same width: as many as `columnWidth` allows.
    case grid
    /// In `columns` columns, each as wide as what is in it wants to be. Where there isn't room for that, the widest give way.
    case table
    /// In columns of the same width, as in a grid. Each goes below the one that ends first, so that pictures of different heights leave no gaps. Where
    /// several end at about the same height, it is the first of them: who reads from one to the next, or goes there with keys, doesn't jump around.
    case lanes
    /// Each at its own `place`.
    case free
    /// Only the first that has the width it would like, or else the last. The others are there, and can't be seen.
    case first
    /// Somebody else says how large it is and where those in it are, which are parts of what it shows: links in a text.
    case leaf
}

/// Where children go in room that is left over.
public enum Alignment: UInt8, BitwiseCopyable, Sendable {
    case start, center, end
    /// Along: the same space between all. Across: as large as the parent.
    case stretch
    /// Across a row: on one line of writing.
    case baseline
}

/// Room at the four sides of a box.
public struct Edges: Equatable, BitwiseCopyable, Sendable {
    /// `start` is where reading starts: on the left in English, on the right in Arabic.
    public var start: Float, top: Float, end: Float, bottom: Float
    public init(start: Float = 0, top: Float = 0, end: Float = 0, bottom: Float = 0) {
        self.start = start; self.top = top; self.end = end; self.bottom = bottom
    }
    public init(_ all: Float) { self.init(start: all, top: all, end: all, bottom: all) }
    public init(across x: Float, along y: Float) { self.init(start: x, top: y, end: x, bottom: y) }
}

/// The directions in which content may be larger than the box.
public struct ScrollAxes: OptionSet, Equatable, BitwiseCopyable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let horizontal = ScrollAxes(rawValue: 1), vertical = ScrollAxes(rawValue: 2)
}

/// Everything a box asks for.
public struct BoxStyle: Equatable, BitwiseCopyable, Sendable {
    public var arrangement = Arrangement.column
    /// Along the arrangement, and across it. In a stack: horizontally and vertically.
    public var justify = Alignment.start, align = Alignment.start
    public var width = Length.fit, height = Length.fit
    public var minimum = SIMD2<Float>(0, 0), maximum = SIMD2<Float>(.infinity, .infinity)
    public var padding = Edges()
    /// Between children.
    public var gap: Float = 0
    /// Whether all children along the arrangement count as large as the largest, as the parts of one control do.
    public var isEven = false
    /// Between lines, in a flow or a grid.
    public var lineGap: Float = 0
    /// The least width of a grid's columns.
    public var columnWidth: Float = 100
    /// How many columns a table has.
    public var columns: UInt16 = 1
    /// Width by height, where the height isn't given otherwise.
    public var aspect: Float = 0
    public var scrolls: ScrollAxes = []
    /// Whether it comes to rest only where a child begins.
    public var snaps = false
    /// Where it is in a parent with a `free` arrangement.
    public var place = SIMD2<Float>(0, 0)
    /// How far it is moved from where it belongs. Nobody else makes room for that.
    public var shift = SIMD2<Float>(0, 0)
    /// Whether its parent is as large as it would be without it, in a stack. In what scrolls from child to child, it is only room at an end.
    public var isExtra = false
    /// Whether it is in nobody's way: it is laid out by itself, and put somewhere by its owner.
    public var isDetached = false
    public init() {}

    /// 0 is horizontal, 1 vertical.
    @inline(__always) func length(_ axis: Int) -> Length { axis == 0 ? width : height }
    @inline(__always) func inset(_ axis: Int) -> Float { axis == 0 ? padding.start + padding.end : padding.top + padding.bottom }
    @inline(__always) func scrolls(_ axis: Int) -> Bool { scrolls.contains(axis == 0 ? .horizontal : .vertical) }
    @inline(__always) func clamp(_ v: Float, _ axis: Int) -> Float { max(min(v, maximum[axis]), minimum[axis]) }

    /// Whether a parent treats a box with this style as one with the other.
    func isPlaced(like o: BoxStyle) -> Bool {
        width == o.width && height == o.height && minimum == o.minimum && maximum == o.maximum && aspect == o.aspect
            && place == o.place && shift == o.shift && isExtra == o.isExtra && isDetached == o.isDetached
    }
}
