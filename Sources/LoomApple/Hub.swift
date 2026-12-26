// LoomApple/Hub.swift
// Lets any number of agents in, through one socket.

import Dispatch
import Foundation
import Loom
import LoomAgents
import LoomFlow
import Network
import Synchronization

/// Answers agents.
///
/// Those who only look get their answers from an outline that is made once for all of them, on whatever thread they come. Those who do something
/// are served together, before the next frame, and hear what came of it when it has.
///
/// A line can begin with `as 12`, which lets one connection speak for many agents, and with `in 2`, for the second window.
nonisolated final class Hub: Sendable {
    typealias Reply = @Sendable (String) -> Void
    private struct Job { var request: Request, author: Author, window: Int, reply: Reply }
    private struct Watcher { var window: Int, seen: UInt32, reply: Reply }
    private struct State {
        /// The latest outlines, unless something has changed since.
        var outlines: [Int: Outline] = [:]
        var jobs: [Job] = [], watchers: [UInt32: Watcher] = [:], connections: UInt32 = 0, isAwake = false
    }
    private let state = Mutex(State())
    private let listener: NWListener?, queue = DispatchQueue(label: "agents", attributes: .concurrent)
    private let path: String
    @MainActor var surfaces: [Int: (title: String, surface: Surface)] = [:]

    /// Where the sockets of all programs are. Only the user can look into it.
    static var folder: String { NSTemporaryDirectory() + "loom" }

    init(_ name: String) {
        try? FileManager.default.createDirectory(atPath: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.folder)
        // Programs that were ended by force have left theirs.
        for f in (try? FileManager.default.contentsOfDirectory(atPath: Self.folder)) ?? [] {
            if let id = f.split(separator: ".").last.flatMap({ Int32($0) }), kill(id, 0) != 0 { try? FileManager.default.removeItem(atPath: "\(Self.folder)/\(f)") }
        }
        path = "\(Self.folder)/\(name.filter { $0.isLetter || $0.isNumber }).\(ProcessInfo.processInfo.processIdentifier)"
        let p = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        p.requiredLocalEndpoint = .unix(path: path)
        listener = try? NWListener(using: p)
    }

    @MainActor func start() {
        listener?.newConnectionHandler = { [self] c in
            // What is said by a connection stays in its order.
            let own = DispatchQueue(label: "agent", target: queue), number = state.withLock { $0.connections += 1; return $0.connections }
            c.stateUpdateHandler = { [self] s in
                switch s { case .cancelled, .failed: state.withLock { _ = $0.watchers.removeValue(forKey: number) }; default: break }
            }
            c.start(queue: own)
            read(c, number, Data())
        }
        listener?.start(queue: queue)
    }
    func stop() { listener?.cancel(); try? FileManager.default.removeItem(atPath: path) }

    // MARK: - Lines

    private func read(_ c: NWConnection, _ number: UInt32, _ rest: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [self] data, _, isDone, error in
            var all = rest
            if let data { all.append(data) }
            var start = all.startIndex
            while let end = all[start...].firstIndex(of: 10) {
                take(String(decoding: all[start..<end], as: UTF8.self), number) { answer in
                    // A line with nothing but a point ends an answer.
                    c.send(content: Data((answer + ".\n").utf8), completion: .contentProcessed { _ in })
                }
                start = end + 1
            }
            // A line this long is no request.
            if isDone || error != nil || all.endIndex - start > 1 << 20 { return c.cancel() }
            read(c, number, Data(all[start...]))
        }
    }

    /// Answers a line.
    func take(_ line: String, _ connection: UInt32, _ reply: @escaping Reply) {
        var rest = Substring(line), agent: UInt32 = 0, window = 1
        func number(after word: String) -> UInt32? {
            guard rest.hasPrefix(word + " ") else { return nil }
            let r = rest.dropFirst(word.count + 1), digits = r.prefix { $0.isNumber }
            guard let n = UInt32(digits) else { return nil }
            rest = r.dropFirst(digits.count).drop { $0 == " " }
            return n
        }
        if let n = number(after: "as") { agent = n }
        if let n = number(after: "in") { window = Int(n) }
        // Who says a number is the same one on every connection. 0 is the person, so that no agent is ever taken for them.
        let author = Author(rawValue: agent > 0 ? agent | 1 << 31 : connection)
        do {
            let r = try Request(String(rest))
            if case .watch = r {
                state.withLock { $0.watchers[connection] = Watcher(window: window, seen: $0.outlines[window]?.epoch ?? 0, reply: reply) }
                return ask(Job(request: .changes(since: .max), author: author, window: window, reply: reply))
            }
            ask(Job(request: r, author: author, window: window, reply: reply))
        } catch { reply("mistake: \(error.text)\n") }
    }

    private func ask(_ j: Job) {
        let o = state.withLock { $0.jobs.isEmpty ? $0.outlines[j.window] : nil }
        if let o, let a = Teller().answer(j.request, o) { return j.reply(a) }
        let isFirst = state.withLock { s in s.jobs.append(j); defer { s.isAwake = true }; return !s.isAwake }
        if isFirst { DispatchQueue.main.async { [self] in MainActor.assumeIsolated { serve() } } }
    }

    // MARK: - On the main thread

    /// Something in a window has changed.
    @MainActor func changed(_ window: Int) {
        let hasWatchers = state.withLock { s in s.outlines[window] = nil; return s.watchers.values.contains { $0.window == window } }
        guard hasWatchers, let surface = surfaces[window]?.surface else { return }
        let o = surface.ui.outline()
        let due = state.withLock { s in
            s.outlines[window] = o
            var due: [Watcher] = []
            for (k, w) in s.watchers where w.window == window && w.seen < o.epoch { if w.seen > 0 { due.append(w) }; s.watchers[k]?.seen = o.epoch }
            return due
        }
        for w in due { queue.async { if let a = Teller().answer(.changes(since: w.seen), o) { w.reply(a) } } }
    }

    /// Does all that agents have asked for since the last time, at once.
    @MainActor private func serve() {
        let jobs = state.withLock { s in defer { s.jobs = []; s.isAwake = false }; return s.jobs }
        var answers: [(Reply, String)] = [], looks: [Job] = [], used = Set<Int>()
        let teller = Teller()
        for j in jobs {
            if case .windows = j.request {
                answers.append((j.reply, surfaces.sorted { $0.key < $1.key }.map { "\($0.key) \"\($0.value.title)\"\n" }.joined()))
                continue
            }
            guard let s = surfaces[j.window]?.surface else { answers.append((j.reply, "there is no window \(j.window)\n")); continue }
            switch j.request {
            case .act, .undo: answers.append((j.reply, s.ui.answer(j.request, by: j.author, teller))); used.insert(j.window)
            case .rows: answers.append((j.reply, s.ui.answer(j.request, by: j.author, teller)))
            default: looks.append(j)
            }
        }
        // What was done is there before anybody hears of it, also when the window can't be seen and has no frames.
        for w in used { if let s = surfaces[w]?.surface { s.update(at: s.ui.time); s.isPending = true; s.wake() } }
        for w in Set(looks.map(\.window)) { if let s = surfaces[w]?.surface { let o = s.ui.outline(); state.withLock { $0.outlines[w] = o } } }
        let outlines = state.withLock { $0.outlines }
        let ready = answers
        queue.async { for (r, a) in ready { r(a) } }
        // They get an outline each could have had alone, on as many cores as there are.
        for part in stride(from: 0, to: looks.count, by: 64) {
            let some = Array(looks[part..<min(part + 64, looks.count)])
            queue.async { for j in some { j.reply(outlines[j.window].flatMap { teller.answer(j.request, $0) } ?? "\n") } }
        }
    }
}
