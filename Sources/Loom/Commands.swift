// Loom/Commands.swift
// What others want to be done.

public import LoomFlow
import LoomFoundation

/// Something that somebody wants to be done.
public struct Command: Sendable {
    /// What is to be done.
    public enum Action: Equatable, Sendable {
        case press, focus
        /// Gives a field, a toggle or a slider a value.
        case set(String)
        /// Brings a row of a list into sight, counted from 0.
        case show(row: Int)
        /// One of those that the program has added.
        case perform(String)
        /// Leaves a note about it, or takes the one away that is there, once what it asks for is done.
        case note(String?)
    }
    public var target: NodeID
    public var action: Action
    public var author: Author
    /// The epoch of what the sender has seen. The command is refused if its target has changed since.
    public var seen: UInt32?
    /// Whether the sender knows that it can't be taken back.
    public var isConfirmed: Bool

    public init(_ target: NodeID, _ action: Action, by author: Author, seen: UInt32? = nil, isConfirmed: Bool = false) {
        self.target = target; self.action = action; self.author = author; self.seen = seen; self.isConfirmed = isConfirmed
    }

    /// What came of it.
    public enum Outcome: Equatable, Sendable {
        /// What comes of it can be seen in this epoch.
        case done(epoch: UInt32)
        /// The element isn't there any more.
        case gone
        /// Somebody else was quicker. This is the epoch in which the element changed.
        case changed(epoch: UInt32)
        case disabled
        /// The element can't do that.
        case unknown
        /// It can't be taken back. Send it again with `isConfirmed`.
        case needsConfirmation
    }
}

extension UI {
    /// Does what somebody wants. What comes of it is there after the next update.
    public mutating func apply(_ c: Command) -> Command.Outcome {
        guard tree.isAlive(c.target) else { return .gone }
        let n = c.target.index, state = tree.nodes[n].state, actions = tree.actions[n]
        if let seen = c.seen, tree.nodes[n].epoch > seen { return .changed(epoch: tree.nodes[n].epoch) }
        if state.contains(.disabled) { return .disabled }
        if state.contains(.grave), !c.isConfirmed, c.author != .person { return .needsConfirmation }

        /// Makes an edit with a name, if there is something to do.
        func act(_ name: String, _ body: ((inout Edit) -> Void)?) -> Bool {
            guard let body else { return false }
            edit(by: c.author) { $0.name = name; body(&$0) }
            return true
        }
        let label = tree.nodes[n].label
        let isKnown = switch c.action {
        case .press: act(label, actions?.press)
        case .set(let v): act(label, actions?.set.map { set in { set(v, &$0) } })
        case .perform(let name): act(name, actions?[name])
        case .focus: tree.nodes[n].flags.contains(.canFocus)
        case .show: tree.lists.has(n)
        case .note(let text): text != nil || tree.notes.has(n)
        }
        if !isKnown { return .unknown }
        if case .focus = c.action { focus(on: n) }
        if case .note(let text) = c.action { note(text ?? "", on: n) }
        if case .show(let row) = c.action { show(row: row, of: n) }
        return .done(epoch: tree.epoch &+ 1)
    }
}
