// LoomApple/Hub.swift
// Lets any number of agents in, through one socket.

import FontGraphics
import Foundation
import Loom
import LoomAgents
import LoomFlow
import LoomSystem
import Synchronization

/// Answers agents.
///
/// Those who only look get their answers from an outline that is made once for all of them, on whatever thread they come. Those who do something
/// are served together, before the next frame, and hear what came of it when it has.
///
/// A line can begin with `as 12`, which lets one connection speak for many agents, and with `in 2`, for the second window.
nonisolated final class Hub: Sendable {
    private typealias Caller = LineServer.Caller
    private struct Job { var request: Request, author: Author, window: Int, caller: Caller }
    private struct Watcher { var window: Int, seen: UInt32 }
    private struct State {
        /// The latest outlines, unless something has changed since.
        var outlines: [Int: Outline] = [:]
        var jobs: [Job] = [], watchers: [Caller: Watcher] = [:]
    }
    private let state = Mutex(State())
    private let server: LineServer?
    @MainActor var surfaces: [Int: (title: String, surface: Surface)] = [:]

    init(_ name: String) {
        server = Meeting.place(of: name).flatMap { LineServer($0) }
        server?.start { [self] in take($0, $1) } gone: { [self] c in state.withLock { _ = $0.watchers.removeValue(forKey: c) } }
    }
    func stop() { server?.stop() }

    /// A line with nothing but a point ends an answer.
    private func reply(to c: Caller, _ text: @autoclosure @escaping @Sendable () -> String) { server?.reply(to: c, text() + ".\n") }

    /// Answers a line.
    private func take(_ line: String, _ caller: Caller) {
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
        let author = Author(rawValue: agent > 0 ? agent | 1 << 31 : caller.number)
        do {
            let r = try Request(String(rest))
            if case .watch = r {
                state.withLock { $0.watchers[caller] = Watcher(window: window, seen: $0.outlines[window]?.epoch ?? 0) }
                return ask(Job(request: .changes(since: .max), author: author, window: window, caller: caller))
            }
            ask(Job(request: r, author: author, window: window, caller: caller))
        } catch { reply(to: caller, "mistake: \(error.text)\n") }
    }

    private func ask(_ j: Job) {
        let o = state.withLock { $0.jobs.isEmpty ? $0.outlines[j.window] : nil }
        if let o, let a = Teller().answer(j.request, o) { return reply(to: j.caller, a) }
        let isFirst = state.withLock { s in s.jobs.append(j); return s.jobs.count == 1 }
        if isFirst { Task.immediate { await serve() } }
    }

    // MARK: - On the main thread

    /// Something in a window has changed.
    @MainActor func changed(_ window: Int) {
        let hasWatchers = state.withLock { s in s.outlines[window] = nil; return s.watchers.values.contains { $0.window == window } }
        guard hasWatchers, let surface = surfaces[window]?.surface else { return }
        let o = surface.ui.outline()
        let due = state.withLock { s in
            s.outlines[window] = o
            var due: [(Caller, since: UInt32)] = []
            for (c, w) in s.watchers where w.window == window && w.seen < o.epoch {
                if w.seen > 0 { due.append((c, w.seen)) }
                s.watchers[c]?.seen = o.epoch
            }
            return due
        }
        for (c, since) in due { reply(to: c, Teller().answer(.changes(since: since), o) ?? "") }
    }

    /// Does all that agents have asked for since the last time, at once.
    @MainActor private func serve() {
        let jobs = state.withLock { s in defer { s.jobs = [] }; return s.jobs }
        let teller = Teller()
        var answers: [(Caller, String)] = [], looks: [Job] = [], used = Set<Int>()
        for j in jobs {
            guard let s = surfaces[j.window]?.surface else { answers.append((j.caller, "there is no window \(j.window)\n")); continue }
            switch j.request {
            case .windows: answers.append((j.caller, surfaces.sorted { $0.key < $1.key }.map { "\($0.key) \"\($0.value.title)\"\n" }.joined()))
            case .act, .undo: answers.append((j.caller, s.ui.answer(j.request, by: j.author, teller))); used.insert(j.window)
            case .rows, .why: answers.append((j.caller, s.ui.answer(j.request, by: j.author, teller)))
            case .picture(let path):
                s.update(at: s.ui.time); s.refresh()
                let isWritten = s.stage.picture().map { FileManager.default.createFile(atPath: path, contents: Data(PNG.encode($0))) } ?? false
                answers.append((j.caller, isWritten ? "done\n" : "this can't be done: nothing could be painted, or written there\n"))
            case .rest:
                guard Rest.path != nil else { answers.append((j.caller, "this can't be done: `loom run` hasn't started it\n")); continue }
                #if os(macOS)
                Program.shared?.rest()
                #endif
            default: looks.append(j)
            }
        }
        // What was done is there before anybody hears of it, also when the window can't be seen and has no frames.
        for w in used { if let s = surfaces[w]?.surface { s.update(at: s.ui.time); s.wake() } }
        for (c, a) in answers { reply(to: c, a) }
        // The others get an outline each could have had alone, and their answers are made on as many cores as the server has threads.
        for (window, jobs) in Dictionary(grouping: looks, by: { $0.window }) {
            guard let o = surfaces[window]?.surface.ui.outline() else { continue }
            state.withLock { $0.outlines[window] = o }
            for j in jobs { reply(to: j.caller, teller.answer(j.request, o) ?? "\n") }
        }
    }
}
