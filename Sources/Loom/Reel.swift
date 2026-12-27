// Loom/Reel.swift
// Pictures of a film on their way to whoever paints them.

public import Film
import Synchronization
import _Concurrency

/// Pictures of a film that wait until it is their time, and the clock that says when that is.
///
/// One task makes pictures and adds them, a bit ahead of the clock. Whoever paints takes the one that belongs to the moment in which the next
/// frame is seen. The interface isn't asked for either, so that a film goes on while the program is busy. If nobody looks, no pictures are made.
public final class Reel: Sendable {
    private struct State {
        var waiting: [(picture: Film.Picture, time: Double)] = []
        var shown: Film.Picture?, number = 0
        /// The time of the film is `start + uptime * rate`.
        var start = 0.0, rate = 0.0
        /// Whether the next picture is shown at once, whatever its time is.
        var isJump = true
        var maker: CheckedContinuation<Void, Never>?

        /// Goes on to the picture for a time.
        mutating func advance(to time: Double) {
            var n = 0
            while n < waiting.count, waiting[n].time <= time { n += 1 }
            if n == 0, isJump, !waiting.isEmpty { n = 1 }
            if n == 0 { return }
            shown = waiting[n - 1].picture; number += n; isJump = false
            waiting.removeFirst(n)
        }
        func time(at uptime: Double) -> Double { start + uptime * rate }
        mutating func takeMaker() -> CheckedContinuation<Void, Never>? { defer { maker = nil }; return maker }
    }
    private let state = Mutex(State())
    /// How many pictures may wait.
    private let most: Int

    /// - Parameter ahead: How many pictures are made before they are needed.
    public init(ahead: Int = 8) { most = max(ahead, 1) }

    // MARK: - The clock

    /// Where the film is at a moment, in seconds. Moments are counted by the time that the computer was awake.
    public func time(at uptime: Double) -> Double { state.withLock { $0.time(at: uptime) } }
    /// How many seconds of the film go by in one, which is 0 while it rests.
    public var rate: Double { state.withLock { $0.rate } }
    /// Lets the film be at a time at a moment, and go on from there.
    public func setClock(_ time: Double, at uptime: Double, rate: Double) { state.withLock { $0.rate = rate; $0.start = time - uptime * rate } }

    // MARK: - Pictures

    /// Forgets the pictures that wait. The last one can still be seen, until another one is added.
    public func clear() {
        let m = state.withLock { s in s.waiting = []; s.isJump = true; return s.takeMaker() }
        m?.resume()
    }
    /// Adds a picture as soon as there is room. Returns false if it comes far too late, so that it is better to go on where the film is now.
    /// - Parameter uptime: Tells what time it is.
    public func add(_ p: Film.Picture, at time: Double, now uptime: () -> Double) async -> Bool {
        while !Task.isCancelled {
            let isDone = state.withLock { s -> Bool? in
                if s.waiting.count >= most { return nil }
                if s.rate > 0, !s.isJump, time < s.time(at: uptime()) - 0.5 { return false }
                s.waiting.append((p, time))
                return true
            }
            if let isDone { return isDone }
            await withTaskCancellationHandler { await withCheckedContinuation { wait($0) } } onCancel: { ring() }
        }
        return true
    }
    private func wait(_ c: CheckedContinuation<Void, Never>) {
        let isEarly = state.withLock { s in if s.waiting.count < most || Task.isCancelled { return true }; s.maker = c; return false }
        if isEarly { c.resume() }
    }
    private func ring() { let m = state.withLock { $0.takeMaker() }; m?.resume() }

    /// The picture for a moment, and a number that is another one for each. `nil` before the first one is there.
    public func picture(at uptime: Double) -> (picture: Film.Picture, number: Int)? {
        let (p, n, m) = state.withLock { s in
            s.advance(to: s.time(at: uptime))
            return (s.shown, s.number, s.waiting.count < most ? s.takeMaker() : nil)
        }
        m?.resume()
        return p.map { ($0, n) }
    }
    /// Whether there is a picture to come that wasn't shown yet and doesn't have to wait.
    public var isWaiting: Bool { state.withLock { $0.isJump && !$0.waiting.isEmpty } }
    /// Whether nothing was shown yet.
    public var isEmpty: Bool { state.withLock { $0.shown == nil } }
}
