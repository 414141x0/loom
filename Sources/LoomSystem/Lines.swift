// LoomSystem/Lines.swift
// Lines of text between programs, through a socket that has a place among the files.

private import CLoomSystem
import LoomFoundation
#if !hasFeature(Embedded)
import Synchronization
#endif

/// Lines from a file, a terminal or another program, one after another.
public struct Lines: ~Copyable {
    fileprivate let source: Descriptor
    private var reader = LineReader(), lines: [String] = [], first = 0, buffer = [UInt8](repeating: 0, count: 1 << 16)
    public init(_ d: consuming Descriptor) { source = d }

    /// Waits for a line. There is none any more at the end.
    public mutating func next() -> String? {
        while first == lines.count {
            lines.removeAll(keepingCapacity: true); first = 0
            let n = source.read(into: &buffer)
            if n == 0 { return reader.finish() }
            if !reader.take(buffer.span.extracting(first: n), { lines.append($0) }) { return nil }
        }
        defer { first += 1 }
        return lines[first]
    }
}

/// A connection to a program that listens.
public struct LineClient: ~Copyable {
    private var lines: Lines
    /// - Parameter path: Where the program listens. `nil` comes back if nobody does.
    public init?(_ path: String) {
        guard let s = Descriptor(path.withPath { sys_socket($0, false) }) else { return nil }
        lines = Lines(s)
    }
    /// Returns whether there was somebody to hear it.
    public func send(_ line: String) -> Bool { lines.source.write(line + "\n") }
    /// Waits for a line. There is none any more when the other one has ended.
    public mutating func receive() -> String? { lines.next() }
}

// There is no `Mutex` in Embedded Swift 6.4, though there will be. Without threads, there is no server.
#if !hasFeature(Embedded)
/// Listens for lines, and answers them, from any number of programs at once.
///
/// Each connection belongs to one of a few threads, which reads from it, and is the only one that writes to it. A thread sleeps until something
/// has come for one of its connections. Nothing is shared but the answers that others leave for it.
public final class LineServer: Sendable {
    /// Who has sent a line, for as long as this server is there.
    public struct Caller: Hashable, Sendable {
        /// Tells this connection from all others, also those before it.
        public let number: UInt32
        fileprivate let socket: Int32, thread: Int
    }
    private enum Letter: Sendable { case new(Caller), answer(Caller, @Sendable () -> String), end }

    /// A thread that takes care of its connections.
    private final class Worker: Sendable {
        let queue: Descriptor
        let letters = Mutex<[Letter]>([])
        init?() { guard let q = Descriptor(sys_queue()) else { return nil }; queue = q }
        func leave(_ l: Letter) {
            let isFirst = letters.withLock { all in all.append(l); return all.count == 1 }
            if isFirst { _ = sys_call(queue.number) }
        }
    }
    /// Only its thread has it.
    private final class Connection {
        let caller: Caller, socket: Descriptor
        var reader = LineReader()
        /// What there wasn't room for yet.
        private var out: [UInt8] = []
        init?(_ c: Caller) { guard let s = Descriptor(c.socket) else { return nil }; caller = c; socket = s }

        func write(_ text: String) { out.append(contentsOf: text.utf8) }
        /// Sends as much as there is room for. Returns `false` if nobody is there any more.
        func flush(_ queue: borrowing Descriptor) -> Bool {
            var done = 0
            defer { out.removeFirst(done) }
            while done < out.count {
                switch socket.write(out.span.bytes.extracting(droppingFirst: done)) {
                case .bytes(let n): done += n
                case .later: return sys_watch(queue.number, socket.number, true) == 0
                case .over: return false
                }
            }
            return true
        }
    }

    private let path: String, listener: Descriptor, workers: [Worker]

    /// - Parameters:
    ///   - path: Where to listen. A file that is there already is in the way.
    ///   - threads: How many answer at once. By default, half of the cores do.
    public init?(_ path: String, threads: Int? = nil) {
        guard let l = Descriptor(path.withPath { sys_socket($0, true) }) else { return nil }
        self.path = path; listener = l
        workers = (0..<max(threads ?? Int(sys_cores()) / 2, 1)).compactMap { _ in Worker() }
        if workers.isEmpty { return nil }
    }

    /// Begins to listen.
    /// - Parameters:
    ///   - line: Gets each line, on the thread of its connection. Lines of the same one come in order.
    ///   - gone: Is called when a connection has ended.
    public func start(line: @escaping @Sendable (String, Caller) -> Void, gone: @escaping @Sendable (Caller) -> Void) {
        for i in workers.indices { Thread.start { [self] in run(i, line, gone) } }
    }
    /// Ends all connections, and removes the file.
    public func stop() {
        Files.remove(path)
        for w in workers { w.leave(.end) }
    }

    /// Answers somebody. The answer is made on the thread of their connection, so that many at once are made on many cores.
    public func reply(to caller: Caller, _ text: @autoclosure @escaping @Sendable () -> String) {
        workers[caller.thread].leave(.answer(caller, text))
    }

    /// What a thread does. The first one also lets the new ones in, and gives each thread its share of them.
    private func run(_ i: Int, _ line: @Sendable (String, Caller) -> Void, _ gone: @Sendable (Caller) -> Void) {
        let me = workers[i]
        var connections: [Int32: Connection] = [:], lastNumber: UInt32 = 0
        var events = [sys_event](repeating: sys_event(), count: 64), input = [UInt8](repeating: 0, count: 1 << 16)
        if i == 0 { _ = sys_watch(me.queue.number, listener.number, false) }

        while true {
            var span = events.mutableSpan
            let n = Int(sys_wait(me.queue.number, &span))
            // Answers are sent together.
            var toSend: [Connection] = [], over: [Connection] = []
            for e in events.prefix(max(n, 0)) {
                if e.is_call {
                    for letter in me.letters.withLock({ all in defer { all = [] }; return all }) {
                        switch letter {
                        case .new(let caller):
                            guard let c = Connection(caller) else { continue }
                            connections[caller.socket] = c
                            _ = sys_watch(me.queue.number, caller.socket, false)
                        case .answer(let caller, let text):
                            guard let c = connections[caller.socket], c.caller == caller else { continue }
                            c.write(text())
                            if toSend.last !== c { toSend.append(c) }
                        case .end: return
                        }
                    }
                } else if i == 0, e.fd == listener.number {
                    while case let socket = sys_accept(listener.number), socket >= 0 {
                        lastNumber += 1
                        let caller = Caller(number: lastNumber, socket: socket, thread: Int(lastNumber) % workers.count)
                        workers[caller.thread].leave(.new(caller))
                    }
                } else if let c = connections[e.fd] {
                    if e.can_write { toSend.append(c); continue }
                    var s = input.mutableSpan
                    var bytes = s.mutableBytes
                    switch c.socket.read(into: &bytes) {
                    case .bytes(let n): if !c.reader.take(input.span.extracting(first: n), { line($0, c.caller) }) { over.append(c) }
                    case .later: break
                    case .over: over.append(c)
                    }
                }
            }
            for c in toSend where !c.flush(me.queue) { over.append(c) }
            for c in over where connections.removeValue(forKey: c.caller.socket) != nil { gone(c.caller) }
        }
    }
}

/// Threads of their own, for what waits most of the time. Everything else is better off in tasks.
enum Thread {
    private static let waiting = Mutex<(last: Int32, bodies: [Int32: @Sendable () -> Void])>((0, [:]))
    static func start(_ body: @escaping @Sendable () -> Void) {
        let n = waiting.withLock { w in w.last += 1; w.bodies[w.last] = body; return w.last }
        // A function of C can't have anything with it, so that it is given a number.
        let r = sys_thread({ n in Thread.waiting.withLock { $0.bodies.removeValue(forKey: n) }?() }, n)
        precondition(r == 0, "There are no more threads")
    }
}
#endif
