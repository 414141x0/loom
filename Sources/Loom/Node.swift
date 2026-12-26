// Loom/Node.swift
// What there is to know about an element, next to its box.

public import LoomFlow
import LoomFoundation

/// The name of an element for as long as it exists.
public struct NodeID: Hashable, BitwiseCopyable, Sendable {
    public let index: Int32
    /// Tells an element from those that had its number before. Numbers are given out again.
    public let generation: UInt32
    public init(index: Int32, generation: UInt32) { self.index = index; self.generation = generation }
    static let none = NodeID(index: -1, generation: 0)
}

/// What an element is to somebody who can't see it.
/// Its raw value is what agents call it.
public enum Role: String, Sendable, CaseIterable {
    /// Only there to arrange others.
    case none
    case window, group, heading, text, image, link, button, toggle, slider, field, list, row, scroll, popover, command, progress
}

/// What is going on with an element.
public struct NodeState: OptionSet, Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let disabled = NodeState(rawValue: 1), focused = NodeState(rawValue: 2)
    public static let selected = NodeState(rawValue: 4), on = NodeState(rawValue: 8)
    /// What it does can't be taken back.
    public static let grave = NodeState(rawValue: 16)

    /// Got the focus from the keyboard, and shows that.
    static let ringed = NodeState(rawValue: 32)
    static let hovered = NodeState(rawValue: 64), pressed = NodeState(rawValue: 128)
    /// Those that are said when the element is made. The others come from pointers and keys.
    static let declared: NodeState = [.disabled, .selected, .on, .grave]
    /// Those that others are told about.
    static let told: NodeState = [.disabled, .focused, .selected, .on, .grave]
}

/// A movement of a finger or a pressed pointer.
public struct Drag: BitwiseCopyable, Sendable {
    public enum Phase: UInt8, BitwiseCopyable, Sendable {
        case began, moved, ended
        /// The person has pressed escape, or the system has taken the finger for something else. Whatever the drag has written into cells is
        /// put back as it was: only what it has done elsewhere is left to do.
        case cancelled
    }
    public var phase: Phase
    /// Where it is, from the corner of the element, and how large that is.
    public var x: Float, y: Float, width: Float, height: Float
    /// How far it is from where it began.
    public var dx: Float, dy: Float
}

/// A change that an element makes when somebody uses it.
public typealias Action = (inout Edit) -> Void

/// What can be done with an element.
struct Actions {
    var press: Action?
    var set: ((String, inout Edit) -> Void)?
    var drag: ((Drag, inout Edit) -> Void)?
    /// Is told when a pointer comes and goes, and when it is pressed and let go.
    var hover: ((Bool, inout Edit) -> Void)?, touch: ((Bool, inout Edit) -> Void)?
    /// Seconds that it has to be held until it does what it does. Those who don't use a pointer confirm it instead.
    var hold: Double?
    /// What it is for, for those who wait there.
    var help: String?
    /// Is told at which child it comes to rest, if it scrolls from one to the next.
    var stop: ((Int, inout Edit) -> Void)?
    /// What a field does when its text is complete, and when somebody deletes before its beginning.
    var submit: Action?, back: Action?
    var named: [(name: String, body: Action)] = []
    /// Keys that press it from anywhere.
    var key: KeyChord?

    subscript(name: String) -> Action? {
        get { named.first { $0.name == name }?.body }
        set {
            let i = named.firstIndex { $0.name == name }
            if let newValue { if let i { named[i].body = newValue } else { named.append((name, newValue)) } } else if let i { named.remove(at: i) }
        }
    }
    /// What agents are told.
    var names: [String] { (press == nil ? [] : ["press"]) + (set == nil ? [] : ["set"]) + named.map { $0.name } }
}
extension Actions {
    /// The names that Loom itself gives.
    static let close = "close", menu = "menu"
}

/// An element of the tree.
struct Node {
    struct Flags: OptionSet, BitwiseCopyable {
        let rawValue: UInt32

        // What has to be done.
        /// It looks different than when it was painted.
        static let repaint = Flags(rawValue: 1)
        /// Something in it does, or has moved, came or went.
        static let path = Flags(rawValue: 1 << 1)
        /// Everything in it has to be painted, whatever it says.
        static let force = Flags(rawValue: 1 << 2)
        static let isNew = Flags(rawValue: 1 << 3)

        // What it is.
        static let canFocus = Flags(rawValue: 1 << 4)
        /// Shown over everything else.
        static let isOverlay = Flags(rawValue: 1 << 5)
        /// In the middle of the window, not next to what it belongs to.
        static let isCentered = Flags(rawValue: 1 << 6)
        /// Kept as it is while something else is shown in its place.
        static let isOut = Flags(rawValue: 1 << 7)
        /// Takes all the room there is if something in it does.
        static let hugs = Flags(rawValue: 1 << 8)
        /// Only there to say what the thing in it is.
        static let names = Flags(rawValue: 1 << 21)
        /// Only there to hold something: glass in it is on the level of what is around it.
        static let isWrapper = Flags(rawValue: 1 << 9)

        // What follows from others.
        /// It takes all the room there is because something in it does.
        static let fillsWidth = Flags(rawValue: 1 << 10), fillsHeight = Flags(rawValue: 1 << 11)
        /// What is written around it is written in light ink.
        static let hasLightInk = Flags(rawValue: 1 << 12)
        /// Glass that lies over something else than what it is in.
        static let floats = Flags(rawValue: 1 << 13)
        /// Removed, and only there until it is out of sight.
        static let isLeaving = Flags(rawValue: 1 << 14)
        /// Next to what it belongs to and not below, as a submenu.
        static let isBeside = Flags(rawValue: 1 << 15)
        /// At an edge of the window: the lower one, or the side where reading ends.
        static let isBelow = Flags(rawValue: 1 << 16), isAtSide = Flags(rawValue: 1 << 17)
        /// Lets everything through to what is under it.
        static let isGhost = Flags(rawValue: 1 << 18)
        /// As large as the window, to put everything behind it out of focus.
        static let isVeil = Flags(rawValue: 1 << 19)
        /// In front of those after it.
        static let isRaised = Flags(rawValue: 1 << 20)
    }

    /// Where it was called from.
    var key = Identity.root
    var generation: UInt32 = 0
    var flags: Flags = .isNew
    var role = Role.none
    var state: NodeState = []
    var look = Look()
    var label = "", value = ""
    var motion: Animation?

    // News, counted in epochs.
    /// When it was made, when it changed last, and when something in it did.
    var born: UInt32 = 0, epoch: UInt32 = 0, inner: UInt32 = 0
    /// Who has caused the last change.
    var author = Author.person
}

extension OptionSet where Self == Element {
    mutating func set(_ e: Self, _ isOn: Bool) { if isOn { insert(e) } else { remove(e) } }
}

/// What elements get from those they are in.
struct Surroundings: Equatable {
    var theme = Theme(isLight: false)
    var isMirrored = false
    var isEnabled = true
    /// Whether what is made now lies over something else, and isn't on glass that does.
    var isOver = false
}

/// Something to be done at a time. Once it was, that time never comes again.
struct Alarm { let id: Identity, body: Action; var due: Double }

/// An object that a program keeps for as long as an element is there.
struct Kept { let key: Identity, object: AnyObject }

/// An element that is made again by itself when something it has read changes.
struct Part {
    var observer: Int32
    var body: (inout UI) -> Void
    /// What it was made from, if the program told.
    var input: Identity?
    var surroundings: Surroundings
}
