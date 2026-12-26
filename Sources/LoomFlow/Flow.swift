// LoomFlow/Flow.swift
// Which values depend on which, and what is out of date.

import LoomFoundation

/// Who has changed something. 0 is the person in front of the screen.
public struct Author: Hashable, BitwiseCopyable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let person = Author(rawValue: 0)
}

/// Where in a program something is declared.
public struct SourcePlace: Hashable, Sendable {
    public let file: String, line: UInt32
    public init(_ file: String, _ line: UInt32) { self.file = file; self.line = line }
    public var text: String { "\(file):\(line)" }
}

/// What cells know of a flow. Several flows, such as those of two windows, can read the same cells.
final class Home {
    /// Changes that came through other flows, and sources whose cells are gone.
    var changes: [(seat: Seat, author: Author)] = [], released: [Int32] = []
    var isGone = false
    /// Called when a change comes from elsewhere.
    var wake: (() -> Void)?
}
/// A number in a flow.
struct Seat {
    let home: Home, number: Int32, place: SourcePlace
    /// What has changed, if somebody wants to know.
    var note = ""
}

/// A graph of sources, rules and observers.
///
/// Writing a source marks what may be out of date and computes nothing. Reading finds out what really is.
/// Edges are records in one array, linked by number. Reading the same things in the same order as last time touches none of them.
public struct Flow: ~Copyable {
    enum Kind: UInt8 { case free, source, rule, observer }
    enum State: UInt8 { case clean, unsure, stale }

    struct Node {
        var kind: Kind
        var state = State.clean
        var author = Author.person
        /// The run that read this last.
        var reader: UInt32 = 0
        var firstInput: Int32 = -1, lastInput: Int32 = -1
        var firstOutput: Int32 = -1
        /// What an observer belongs to. The graph doesn't care.
        var owner: Int32 = -1
        /// When a source or a rule last had another value, and when an observer last ran.
        var changed: UInt32 = 0
    }
    struct Edge {
        var source: Int32, target: Int32
        var nextInput: Int32 = -1
        var previousOutput: Int32 = -1, nextOutput: Int32 = -1
    }

    private(set) var nodes = UniqueArray<Node>()
    private var edges = UniqueArray<Edge>()
    private var freeNodes: [Int32] = [], freeEdges: [Int32] = []
    /// How to compute rules again, which tells whether the value is another one, and what to do when nobody reads them any more.
    private var rules: [Int32: (compute: (inout Flow) -> Bool, forget: () -> Void)] = [:]
    let home = Home()
    /// What runs now, and the last of its inputs that was read.
    private var target: Int32 = -1, cursor: Int32 = -1, run: UInt32 = 0, runs: UInt32 = 0
    private var stack: [Int32] = []
    /// Rules that nobody reads any more, unless somebody does before the outermost run ends.
    private var unread: [Int32] = []
    /// Observers that may have to run, in the order in which they were reached.
    public private(set) var waiting: [Int32] = []
    /// Counts changes.
    private var clock: UInt32 = 0
    /// What was changed last about sources, by their numbers. It is only noted while ``explains`` is on.
    private var notes: [Int32: String] = [:]
    /// Whether to note what changes, for ``reasons(for:)``.
    public var explains = false { didSet { if !explains { notes = [:] } } }
    /// Reads leave no trace while this is off.
    public var isRecording = true

    public init() {}
    deinit { home.isGone = true; home.wake = nil }

    /// Is called when something here is out of date because of a change that was made through another flow.
    public var wake: (() -> Void)? { get { home.wake } nonmutating set { home.wake = newValue } }

    /// Sources, rules and observers there are.
    public var count: Int { nodes.count &- freeNodes.count }
    public var edgeCount: Int { edges.count &- freeEdges.count }

    // MARK: - Nodes

    private mutating func add(_ kind: Kind) -> Int32 {
        if let i = freeNodes.popLast() { nodes[i] = Node(kind: kind); return i }
        nodes.append(Node(kind: kind))
        return Int32(truncatingIfNeeded: nodes.count &- 1)
    }
    public mutating func addSource() -> Int32 { add(.source) }
    public mutating func addRule(_ compute: @escaping (inout Flow) -> Bool, forget: @escaping () -> Void = {}) -> Int32 {
        let i = add(.rule)
        nodes[i].state = .stale
        rules[i] = (compute, forget)
        return i
    }
    /// - Parameter owner: A number of yours, to know whose observer it is.
    public mutating func addObserver(for owner: Int32 = -1) -> Int32 {
        let i = add(.observer)
        nodes[i].owner = owner
        return i
    }
    /// `nil` if it was removed in the meantime.
    public func owner(of i: Int32) -> Int32? { nodes[i].kind == .observer ? nodes[i].owner : nil }

    public mutating func remove(_ i: Int32) {
        dropInputs(of: i, after: -1)
        var e = nodes[i].firstOutput
        while e >= 0 { let next = edges[e].nextOutput; dropInput(e, of: edges[e].target); e = next }
        if let r = rules.removeValue(forKey: i) { r.forget() }
        nodes[i].kind = .free
        nodes[i].state = .clean
        freeNodes.append(i)
    }

    // MARK: - Writing

    /// Says that a source has another value now.
    public mutating func changed(_ source: Int32, by author: Author = .person) {
        clock &+= 1
        nodes[source].author = author; nodes[source].changed = clock
        spread(from: source, author)
    }

    /// Those that have read it are stale, and all that hangs on them is unsure.
    private mutating func spread(from source: Int32, _ author: Author) {
        var pending: [Int32] = [], state = State.stale
        var from = source
        while true {
            var e = nodes[from].firstOutput
            while e >= 0 {
                let t = edges[e].target, old = nodes[t].state
                if old.rawValue < state.rawValue { nodes[t].state = state }
                if old == .clean {
                    nodes[t].author = author
                    if nodes[t].kind == .observer { waiting.append(t) } else { pending.append(t) }
                }
                e = edges[e].nextOutput
            }
            state = .unsure
            guard let next = pending.popLast() else { return }
            from = next
        }
    }

    // MARK: - Reading

    /// Notes that what runs now depends on this.
    public mutating func read(_ source: Int32) {
        guard target >= 0, isRecording else { return }
        // Twice in one run is as good as once.
        if nodes[source].reader == run { return }
        nodes[source].reader = run
        let next = cursor < 0 ? nodes[target].firstInput : edges[cursor].nextInput
        if next >= 0, edges[next].source == source { cursor = next; return }
        // Something else than last time.
        let edge = Edge(source: source, target: target, nextInput: next, previousOutput: -1, nextOutput: nodes[source].firstOutput)
        let e: Int32
        if let i = freeEdges.popLast() { e = i; edges[i] = edge } else { edges.append(edge); e = Int32(truncatingIfNeeded: edges.count &- 1) }
        if edge.nextOutput >= 0 { edges[edge.nextOutput].previousOutput = e }
        nodes[source].firstOutput = e
        if cursor < 0 { nodes[target].firstInput = e } else { edges[cursor].nextInput = e }
        if next < 0 { nodes[target].lastInput = e }
        cursor = e
    }

    /// Runs a body, and notes everything it reads as the inputs of `i`.
    public struct Run { var target: Int32, cursor: Int32, run: UInt32 }
    /// Starts to note what is read. Give the result to `end`.
    public mutating func begin(_ i: Int32) -> Run {
        let outer = Run(target: target, cursor: cursor, run: run)
        runs &+= 1
        target = i; cursor = -1; run = runs
        nodes[i].state = .clean
        if nodes[i].kind == .observer { nodes[i].changed = clock }
        return outer
    }
    public mutating func end(_ outer: Run) {
        dropInputs(of: target, after: cursor)
        target = outer.target; cursor = outer.cursor; run = outer.run
        if target < 0 { tidy() }
    }
    private mutating func tidy() {
        while stack.isEmpty, target < 0, let i = unread.popLast() { if nodes[i].kind == .rule, nodes[i].firstOutput < 0 { remove(i) } }
    }
    /// A rule is only kept up to date while something depends on it.
    mutating func forgetIfUnread(_ i: Int32) { if target < 0 { unread.append(i); tidy() } }

    /// Makes sure that a rule has the right value.
    public mutating func refresh(_ i: Int32) {
        if nodes[i].state == .clean { return }
        // Rules this one hangs on come first, however deep they are, without recursion.
        let base = stack.count
        stack.append(i)
        while stack.count > base {
            let n = stack[stack.count &- 1]
            if nodes[n].state == .unsure {
                var e = nodes[n].firstInput, needsOther = false
                while e >= 0 {
                    let s = edges[e].source
                    if nodes[s].kind == .rule, nodes[s].state != .clean { stack.append(s); needsOther = true; break }
                    if nodes[n].state == .stale { break }
                    e = edges[e].nextInput
                }
                if needsOther { continue }
                if nodes[n].state == .unsure { nodes[n].state = .clean }
            }
            if nodes[n].state == .stale, nodes[n].kind == .rule, let compute = rules[n]?.compute {
                let outer = begin(n)
                let isOther = compute(&self)
                end(outer)
                if isOther {
                    // Only now is it known that those who read it have to run.
                    nodes[n].changed = clock
                    var e = nodes[n].firstOutput
                    while e >= 0 {
                        let t = Int(edges[e].target)
                        if nodes[t].state == .unsure { nodes[t].state = .stale }
                        e = edges[e].nextOutput
                    }
                }
            }
            stack.removeLast()
        }
    }

    /// Whether an observer has to run. Brings the rules it has read up to date to find out.
    public mutating func needsRun(_ i: Int32) -> Bool {
        if nodes[i].kind != .observer { return false }
        refresh(i)
        return nodes[i].state == .stale
    }

    /// Lets an observer run, whether something it has read has changed or not.
    public mutating func stale(_ i: Int32) {
        if nodes[i].state == .clean { waiting.append(i) }
        nodes[i].state = .stale
    }

    /// Puts the observers that were reached since the last call into a list, instead of what is in it. Its memory is used for the next ones.
    public mutating func takeWaiting(into list: inout [Int32]) {
        listen()
        list.removeAll(keepingCapacity: true)
        swap(&list, &waiting)
    }

    /// Takes in what has happened elsewhere.
    private mutating func listen() {
        if !home.changes.isEmpty { let c = home.changes; home.changes = []; for (s, author) in c { note(s); changed(s.number, by: author) } }
        if !home.released.isEmpty { let r = home.released; home.released = []; for n in r { remove(n) } }
    }
    mutating func note(_ s: Seat) { if explains { notes[s.number] = s.place.text + s.note } }

    /// What of all that an observer has read is new since it ran last: where it is declared, and what it was and is.
    public func reasons(for i: Int32) -> [String] {
        var all: [String] = [], pending = [i], seen: Set<Int32> = []
        while let n = pending.popLast() {
            var e = nodes[n].firstInput
            while e >= 0 {
                let s = edges[e].source
                e = edges[e].nextInput
                guard nodes[s].changed > nodes[i].changed, seen.insert(s).inserted else { continue }
                if nodes[s].kind == .rule { pending.append(s) } else { all.append(notes[s] ?? "something") }
            }
        }
        return all
    }
    public var hasWaiting: Bool { !waiting.isEmpty || !home.changes.isEmpty }

    /// Who has caused the last change of this.
    public func author(of i: Int32) -> Author { nodes[i].author }

    // MARK: - Edges

    private mutating func dropInputs(of i: Int32, after kept: Int32) {
        var e = kept < 0 ? nodes[i].firstInput : edges[kept].nextInput
        if e < 0 { return }
        if kept < 0 { nodes[i].firstInput = -1 } else { edges[kept].nextInput = -1 }
        nodes[i].lastInput = kept
        while e >= 0 {
            let next = edges[e].nextInput, s = edges[e].source
            unlink(e)
            if nodes[s].kind == .rule, nodes[s].firstOutput < 0 { unread.append(s) }
            e = next
        }
    }
    private mutating func dropInput(_ e: Int32, of t: Int32) {
        var last: Int32 = -1, at = nodes[t].firstInput
        while at >= 0, at != e { last = at; at = edges[at].nextInput }
        guard at >= 0 else { return }
        let next = edges[e].nextInput
        if last < 0 { nodes[t].firstInput = next } else { edges[last].nextInput = next }
        if next < 0 { nodes[t].lastInput = last }
        unlink(e)
    }
    /// Takes an edge out of the list of its source, and frees it.
    private mutating func unlink(_ e: Int32) {
        let edge = edges[e]
        if edge.previousOutput < 0 { nodes[edge.source].firstOutput = edge.nextOutput }
        else { edges[edge.previousOutput].nextOutput = edge.nextOutput }
        if edge.nextOutput >= 0 { edges[edge.nextOutput].previousOutput = edge.previousOutput }
        freeEdges.append(e)
    }
}
