// LoomMedia/Media.swift
// What is in a file, and the two tasks that make pictures and sound of it.

import Executors
import Film
import Loom
import LoomSystem
import Movies
import Sound
import Synchronization
import _Concurrency

private nonisolated struct Unreadable: Error {}

/// What can be played of a file.
nonisolated struct Media: Sendable {
    let data: [UInt8]
    var film: MovieTrack?, sounds: [MovieTrack] = [], sound: SoundFile?, texts: [MovieTrack] = []
    var duration = 0.0

    /// Looks into a file, away from the interface.
    @concurrent static func open(_ data: [UInt8]) async throws -> Media { try Media(data) }
    private init(_ data: [UInt8]) throws {
        self.data = data
        guard Movie.canRead(data.span) else {
            let s = try SoundFile(data)
            sound = s; duration = s.duration
            return
        }
        let movie = try Movie(data.span)
        film = movie.tracks.first { t in t.kind == .picture && t.scale > 0 && !t.samples.isEmpty && (try? FilmReader(data, t)) != nil }
        sounds = movie.tracks.filter { t in t.kind == .sound && (try? SoundFile(data, t)) != nil }
        texts = movie.tracks.filter { $0.hasCaptions }
        if let t = sounds.first(where: { $0.isOn }) ?? sounds.first { sound = try SoundFile(data, t) }
        guard film != nil || sound != nil else { throw Unreadable() }
        duration = max(film.map { $0.delay + $0.duration } ?? 0, sound?.duration ?? 0)
    }
    func delay(of s: MovieTrack?) -> Double { s?.delay ?? 0 }

    /// How large the film is, as it is seen.
    var size: SIMD2<Float> {
        guard let film else { return .zero }
        // Pixels needn't be squares. What is seen of them is as high as the film has rows.
        let s = film.shownSize.min() > 0 ? film.shownSize : SIMD2<Double>(film.size), high = Double(film.size.y), size = SIMD2<Float>(SIMD2(s.x * high / s.y, high))
        return film.quarterTurns & 1 == 0 ? size : SIMD2(size.y, size.x)
    }
    /// How many pictures may be ready. Those of a large film take more memory, of which these have no more than about 50 MB.
    var ahead: Int { film.map { min(max(50_000_000 / max($0.size.x * $0.size.y * ($0.codec == "avc1" || $0.codec == "avc3" ? 3 : 6) / 2, 1), 3), 5) } ?? 1 }
    /// How many pictures are made at the same time: twice as many as it takes, by what one core does, since some are harder than others. More would only need more memory.
    var workers: Int {
        guard let film, film.duration > 0 else { return 1 }
        let pixels = Double(film.size.x * film.size.y) * Double(film.samples.count) / film.duration
        return min(max(Int((pixels / 60_000_000).rounded(.up)), 2), 12)
    }
}

/// Something that is on or off, and that others can wait for.
nonisolated final class Gate: Sendable {
    private struct State { var isOpen: Bool, waiting: [CheckedContinuation<Void, Never>] = [] }
    private let state: Mutex<State>
    init(isOpen: Bool = false) { state = Mutex(State(isOpen: isOpen)) }
    var isOpen: Bool { state.withLock { $0.isOpen } }
    func open() { release { $0.isOpen = true } }
    func close() { state.withLock { $0.isOpen = false } }
    private func release(_ change: (inout sending State) -> Void) {
        let all = state.withLock { s in change(&s); defer { s.waiting = [] }; return s.waiting }
        for c in all { c.resume() }
    }
    /// Waits until it is open, or until the task is cancelled.
    func pass() async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                let isEarly = state.withLock { s in if s.isOpen || Task.isCancelled { return true }; s.waiting.append(c); return false }
                if isEarly { c.resume() }
            }
        } onCancel: { release { _ in } }
    }
}

/// The player, for a task that goes on as long as it plays. Whoever lets go of the player ends that. In Embedded Swift nothing can be held
/// loosely, and it has to be paused first.
struct Loose {
    #if hasFeature(Embedded)
    let player: Player?
    #else
    weak let player: Player?
    #endif
}

extension Media {
    /// Adds the pictures from a time on to a reel, as fast as they are taken from there.
    /// - Parameters:
    ///   - isExact: Whether it has to be the very picture of that time. If not, it is one shortly before it that needs no other ones.
    ///   - isEndless: Whether it begins again after the end. The clock doesn't, but goes on.
    ///   - arrived: Is opened when the first one is there, or when there is none.
    @concurrent func show(on reel: Reel, from start: Double, isExact: Bool, isEndless: Gate, arrived: Gate) async {
        if let track = film, var reader = try? FilmReader(data, track) {
            // Times that are beyond the end belong to a later round.
            var round = duration > 0 ? (start / duration).rounded(.down) * duration : 0, from = start - round, isExact = isExact
            if !isEndless.isOpen { round = 0; from = start }
            while !Task.isCancelled {
                let wanted = track.start + Int(((from - track.delay) * Double(track.scale)).rounded())
                // The one that is still seen at that time has begun before it.
                let shown = isExact ? track.samples.reduce(Int.min) { $1.shown <= wanted ? max($0, $1.shown) : $0 } : track.samples[track.key(before: wanted)].shown
                reader.seek(to: max(shown, track.samples[0].shown))
                var isLate = false
                try? await reader.forEach(workers: workers, ahead: workers) { p in
                    let t = round + track.delay + Double(p.time - track.start) / Double(track.scale)
                    guard await reel.add(p, at: t, now: { Clock.uptime }) else { isLate = true; return false }
                    arrived.open()
                    return !Task.isCancelled
                }
                if isLate {
                    // Nobody has looked for a while, or it can't be made as fast as it goes by. It goes on where the clock is.
                    reel.clear()
                    let now = reel.time(at: Clock.uptime)
                    if isEndless.isOpen, duration > 0 { round = (now / duration).rounded(.down) * duration }
                    from = now - round; isExact = true
                } else if isEndless.isOpen, duration > 0 { round += duration; from = 0; isExact = true } else { break }
            }
        }
        arrived.open()
    }

    /// Writes the sound from a time on into a speaker, as fast as it is heard.
    /// - Parameter isPlaying: While it is closed, nothing is heard, and this task sleeps.
    @concurrent func play(_ track: MovieTrack?, on speaker: Speaker, from start: Double, speed: Double, isPlaying: Gate, isEndless: Gate) async {
        guard let file = sound else { return }
        let n = file.channels, rate = Double(file.rate), out = speaker.channels, late = delay(of: track)
        var from = isEndless.isOpen && duration > 0 ? start.truncatingRemainder(dividingBy: duration) : start
        /// Writes samples of as many channels as the speaker has.
        func write(_ part: [Float]) async {
            var at = 0
            while at < part.count, !Task.isCancelled {
                at += speaker.write(part.span.extracting(at..<part.count)) * out
                if at < part.count { await isPlaying.pass(); _ = await Executors.sleep(nanoseconds: 40_000_000) }
            }
        }
        func rest(_ seconds: Double) async { if seconds > 0 { await write([Float](repeating: 0, count: Int(seconds / speed * rate) * out)) } }
        while !Task.isCancelled {
            await rest(late - from)
            var reader = SoundReader(file), written = 0
            let first = min(Int(max(from - late, 0) * rate), file.count)
            reader.seek(to: first)
            var stretcher = Stretcher(rate: file.rate, channels: n, speed: speed, start: first)
            while !Task.isCancelled {
                var part: [Float]
                if speed == 1 {
                    part = [Float](repeating: 0, count: 1024 * n)
                    var span = part.mutableSpan
                    let got = reader.read(into: &span)
                    part.removeLast((1024 - got) * n)
                } else { part = stretcher.next(&reader) }
                if part.isEmpty { break }
                written += part.count / n
                await write(n == out ? part : Self.mixed(part, n))
            }
            // Pictures and sound rarely end together, but they begin together again.
            guard isEndless.isOpen, duration > 0 else { break }
            await rest(duration - max(from, late) - Double(written) / rate * speed)
            from = 0
        }
    }
    /// Two channels of more: left, right, middle, deep, then pairs from behind and beside.
    static func mixed(_ part: [Float], _ n: Int) -> [Float] {
        var all = [Float](repeating: 0, count: part.count / n * 2), to = all.mutableSpan
        let from = part.span, k: Float = 0.7071, whole: Float = n > 4 ? 0.5 : 0.6
        for i in 0..<part.count / n {
            var l = from[i &* n], r = from[i &* n &+ 1]
            if n > 2 { let m = from[i &* n &+ 2] * k; l += m; r += m }
            if n == 5 { l += from[i &* n &+ 3] * k; r += from[i &* n &+ 4] * k }
            if n > 5 { for c in stride(from: 4, to: n - 1, by: 2) { l += from[i &* n &+ c] * k; r += from[i &* n &+ c &+ 1] * k } }
            to[2 &* i] = l * whole; to[2 &* i &+ 1] = r * whole
        }
        return all
    }
}
