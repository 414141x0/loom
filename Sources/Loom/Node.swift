// Loom/Node.swift
// What the interface knows about an element, next to its box.

import FontLayout
public import LoomFlow
import LoomLayout

/// The name of an element for as long as it exists.
public struct NodeID: Hashable, BitwiseCopyable, Sendable {
    public let index: Int32
    /// Numbers are given out again. This tells an element from those that had its number before.
    public let generation: UInt32
    public init(index: Int32, generation: UInt32) { self.index = index; self.generation = generation }
}

/// What an element is to somebody who can't see it.
public enum Role: UInt8, Sendable, CaseIterable {
    /// Only there to arrange others.
    case none
    case window, group, heading, text, image, link, button, toggle, slider, field, list, row, scroll, popover, command, progress
}

public struct NodeState: OptionSet, Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let disabled = NodeState(rawValue: 1), focused = NodeState(rawValue: 2), selected = NodeState(rawValue: 4), on = NodeState(rawValue: 8)
    /// What it does can't be taken back.
    public static let grave = NodeState(rawValue: 16)
    static let hovered = NodeState(rawValue: 64), pressed = NodeState(rawValue: 128)
    /// Those that others are told about.
    var told: NodeState { intersection([.disabled, .focused, .selected, .on, .grave]) }
}

/// A movement of a finger or a pressed pointer.
public struct Drag: BitwiseCopyable, Sendable {
    public enum Phase: UInt8, BitwiseCopyable, Sendable { case began, moved, ended }
    public var phase: Phase
    /// Where it is, from the corner of the element, and how large that is.
    public var x: Float, y: Float, width: Float, height: Float
    /// How far it is from where it began.
    public var dx: Float, dy: Float
}

/// What can be done with an element.
struct Actions {
    var press: ((inout Edit) -> Void)?
    var set: ((String, inout Edit) -> Void)?
    var drag: ((Drag, inout Edit) -> Void)?
    var named: [(name: String, body: (inout Edit) -> Void)] = []
    var key: KeyChord?
    var isEmpty: Bool { press == nil && set == nil && drag == nil && named.isEmpty }
}

struct Node {
    struct Flags: OptionSet, BitwiseCopyable {
        let rawValue: UInt16
        /// Looks different than when it was painted.
        static let repaint = Flags(rawValue: 1)
        /// Something in it does, or has moved, or came or went.
        static let path = Flags(rawValue: 2)
        /// It was too far away for something in it to be painted.
        static let isPartial = Flags(rawValue: 4)
        static let canFocus = Flags(rawValue: 8)
        /// Nothing under it can be reached by a pointer.
        static let isOpaque = Flags(rawValue: 16)
        static let isOverlay = Flags(rawValue: 32)
        static let isNew = Flags(rawValue: 64)
        /// In a part that reads from right to left.
        static let mirrored = Flags(rawValue: 128)
        /// Everything in it has to be painted, whatever it says.
        static let force = Flags(rawValue: 256)
        /// Its label is that of what is in it.
        static let isHidden = Flags(rawValue: 512)
        /// Glass that lies over something else than what it is in.
        static let floats = Flags(rawValue: 1024)
        /// What is written around it is written in light ink.
        static let hasLightInk = Flags(rawValue: 2048)
        /// It takes all the room there is because something in it does.
        static let fillsWidth = Flags(rawValue: 4096), fillsHeight = Flags(rawValue: 8192)
        /// In the middle of the window, not next to what it belongs to.
        static let isCentered = Flags(rawValue: 16384)
        /// Kept as it is while something else is shown in its place.
        static let isOut = Flags(rawValue: 32768)
    }

    /// Where it was called from.
    var key: UInt64 = 0
    var generation: UInt32 = 0
    var flags: Flags = [.isNew]
    var role = Role.none
    var state: NodeState = []
    var look = Look()
    var label = "", value = ""
    /// Numbers in the arrays of these, or -1.
    var text: Int32 = -1, part: Int32 = -1, actions: Int32 = -1, space: Int32 = -1, field: Int32 = -1, list: Int32 = -1, art: Int32 = -1
    /// The first of the values that the program keeps here.
    var kept: Int32 = -1
    /// Its number among glass that can run together, or -1.
    var pane: Int32 = -1
    var motion: Spring?
    var hugs = false, isWrapper = false

    /// Where its instances begin, counted from its parent's, and how many there are: its own, and with those in it.
    var start: Int32 = 0, own: Int32 = 0, total: Int32 = 0
    /// Where it was painted, in pixels from where its parent was.
    var painted = SIMD2<Int32>(0, 0), paintedSize = SIMD2<Int32>(-1, -1)

    /// When it changed last, and when something in it did.
    var epoch: UInt32 = 0, inner: UInt32 = 0
    /// When it was made.
    var born: UInt32 = 0
    var author = Author.person
}

/// What elements get from those they are in.
struct Surroundings: Equatable {
    var theme = Theme(isLight: false, accent: Color(0x2F6FED), danger: Color(0xD1343A))
    var isMirrored = false
    var isEnabled = true
    /// Whether what is made now lies over something else, and isn't on glass that does.
    var isOver = false
}

/// Something that runs again by itself.
struct Part {
    var node: Int32
    var observer: Int32
    var body: (inout UI) -> Void
    /// What it was made from, if the program told.
    var input: UInt64?
    var surroundings: Surroundings
    var prefix: UInt64
}

/// A value that lives as long as an element.
struct Kept { var key: UInt64, object: AnyObject, next: Int32 }

/// An array whose places are used again.
struct Slots<Element> {
    var all: [Element?] = []
    private var free: [Int32] = []
    init() {}
    mutating func add(_ e: Element) -> Int32 {
        if let i = free.popLast() { all[Int(i)] = e; return i }
        all.append(e)
        return Int32(truncatingIfNeeded: all.count &- 1)
    }
    mutating func remove(_ i: Int32) { all[Int(i)] = nil; free.append(i) }
    var count: Int { all.count &- free.count }
}

public enum Key: Equatable, Hashable, Sendable {
    case character(UInt32), enter, escape, tab, space, up, down, left, right, pageUp, pageDown, home, end, delete
}
public struct Modifiers: OptionSet, Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let command = Modifiers(rawValue: 1), shift = Modifiers(rawValue: 2), option = Modifiers(rawValue: 4), control = Modifiers(rawValue: 8)
}
/// Keys that are pressed together.
public struct KeyChord: Equatable, Hashable, Sendable {
    public var key: Key, modifiers: Modifiers
    public init(_ key: Key, _ modifiers: Modifiers = []) { self.key = key; self.modifiers = modifiers }
    public static func command(_ c: Unicode.Scalar, _ more: Modifiers = []) -> KeyChord { KeyChord(.character(c.value), more.union(.command)) }
}
