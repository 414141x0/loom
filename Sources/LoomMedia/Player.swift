// LoomMedia/Player.swift
// Plays films and sound.

import Executors
import Film
import Loom
import LoomFlow
import LoomFoundation
import LoomSystem
public import LoomViews
public import Movies
import Sound
import _Concurrency

/// Plays a film, or a sound without one.
///
///     let player = Player(bytes)
///     var body: some View { VideoPlayer(player) }
///
/// Everything about it can be read by views: they are made again when it changes. Films are decoded on several cores a bit ahead of time, and
/// each picture is painted when it is its turn, even while the program is busy with something else. The clock is that of the speaker, so that
/// lips and words stay together.
public final class Player {
    public enum Status: Sendable, Equatable { case loading, ready, failed }
    @Shared public private(set) var status = Status.loading
    @Shared public private(set) var isPlaying = false
    /// Where it is, in seconds. It is brought up to date about ten times a second.
    @Shared public private(set) var time = 0.0
    @Shared public private(set) var duration = 0.0
    /// Whether it has come to its end. Playing begins again from there.
    @Shared public private(set) var isAtEnd = false
    /// What is said now, if captions are on.
    @Shared public private(set) var caption = ""
    /// The names of the languages it can be heard and read in, such as "de".
    @Shared public private(set) var languages: [String] = []
    @Shared public private(set) var captionLanguages: [String] = []
    /// Another one whenever it has gone to another place.
    @Shared private(set) var moment = 0

    /// How many seconds go by in one: 2 is twice as fast. The sound stays as high as it is.
    @Shared public private(set) var speed = 1.0
    /// From 0 to 1.
    @Shared public private(set) var volume = 1.0
    @Shared public private(set) var isMuted = false
    /// The language that is heard, and the one that is read, as their number in the lists of them.
    @Shared public private(set) var language: Int?
    @Shared public private(set) var captionLanguage: Int?

    private(set) var reel = Reel(), size = SIMD2<Float>.zero, turns = 0
    private var media: Media?, speaker: Speaker?, captions: [Caption] = [], own: [Caption]?
    private let isOn = Gate(), isEndless = Gate()
    private var pictures: Task<Void, Never>?, sound: Task<Void, Never>?, clock: Task<Void, Never>?, moving: Task<Void, Never>?, settling: Task<Void, Never>?, reading: Task<Void, Never>?, other: Task<Void, Never>?
    /// Which sample of the speaker belongs to which time.
    private var heard = (sample: 0.0, time: 0.0)
    /// Where to go once it has got to where it goes now.
    private var next: (time: Double, isExact: Bool)?

    /// Is called before something is heard. On some platforms, the system has to be told.
    public static var willBeHeard: () -> Void = {}

    /// - Parameters:
    ///   - source: Where the bytes of the file come from: MP4, MOV, WebM or Matroska, or a sound in any format that there is a decoder for.
    ///   - loops: Whether it begins again after the end, without a gap.
    public init(_ source: MediaSource, loops: Bool = false, captions: [Caption]? = nil) {
        own = captions
        if loops { isEndless.open() }
        moving = Task { take(try? await Media.open(source)) }
    }
    public convenience init(_ data: [UInt8], loops: Bool = false, captions: [Caption]? = nil) { self.init(MediaSource(data), loops: loops, captions: captions) }
    /// The file at a path, of which only is in memory what is needed next.
    public convenience init(path: String, loops: Bool = false, captions: [Caption]? = nil) {
        self.init(OpenFile(path).map { f in MediaSource(count: f.count) { f.read($0) } } ?? MediaSource([]), loops: loops, captions: captions)
    }
    isolated deinit { for t in [pictures, sound, clock, moving, settling, reading, other] { t?.cancel() } }

    private func take(_ m: Media?) {
        moving = nil
        guard let m else { status = .failed; return }
        media = m; duration = m.duration; size = m.size; turns = m.film?.quarterTurns ?? 0
        reel = Reel(ahead: m.ahead)
        languages = m.sounds.map { $0.language }
        captionLanguages = own == nil ? m.texts.map { $0.language } : ["und"]
        language = m.sounds.firstIndex { $0.isOn } ?? (m.sounds.isEmpty ? nil : 0)
        captions = own ?? []
        if own != nil { captionLanguage = 0 }
        makeSpeaker()
        status = .ready
        // Somebody may have wanted something already.
        go(to: next?.time ?? 0, isExact: true)
    }
    private func makeSpeaker() {
        speaker = media?.sound.flatMap { Speaker(rate: Double($0.rate), channels: min($0.channels, 2)) }
        speaker?.setVolume(isMuted ? 0 : Float(volume * volume))
    }

    // MARK: - What it can do

    public func play() {
        if isPlaying { return }
        isPlaying = true
        if status == .ready, moving == nil { if isAtEnd { go(to: 0, isExact: true) } else { run() } }
    }
    public func pause() {
        if !isPlaying { return }
        isPlaying = false
        stop()
    }
    public func toggle() { if isPlaying { pause() } else { play() } }
    /// Goes to a time, and shows its very picture.
    public func seek(to t: Double) { settling?.cancel(); go(to: t, isExact: true) }
    public func skip(_ seconds: Double) { seek(to: (next?.time ?? time) + seconds) }
    /// Goes to about a time, as fast as somebody moves a slider, and to exactly that time once they rest.
    public func scrub(to t: Double) {
        go(to: t, isExact: false)
        settling?.cancel()
        settling = Task { if await Executors.sleep(nanoseconds: 120_000_000) { go(to: t, isExact: true) } }
    }
    /// - Parameter v: From 0.25 to 4.
    public func setSpeed(_ v: Double) {
        let v = min(max(v, 0.25), 4)
        if v == speed { return }
        speed = v
        changeSound()
    }
    public func setVolume(_ v: Double) { volume = min(max(v, 0), 1); isMuted = false; speaker?.setVolume(Float(volume * volume)) }
    public func setMuted(_ v: Bool) { isMuted = v; speaker?.setVolume(v ? 0 : Float(volume * volume)) }
    public func setLoops(_ v: Bool) { if v { isEndless.open() } else { isEndless.close() } }
    /// Lets it be heard in another of its ``languages``.
    public func setLanguage(_ i: Int) {
        guard let m = media, m.sounds.indices.contains(i), i != language else { return }
        language = i
        other?.cancel()
        other = Task {
            guard let s = await m.sound(i), !Task.isCancelled else { return }
            media?.sound = s
            changeSound(isOther: true)
        }
    }
    /// Shows captions in one of the ``captionLanguages``, or none.
    public func setCaptionLanguage(_ i: Int?) {
        captionLanguage = i
        reading?.cancel()
        if own == nil {
            captions = []
            if let i, let media {
                reading = Task {
                    let all = await media.captions(i)
                    if !Task.isCancelled { captions = all; look() }
                }
            }
        }
        look()
    }

    // MARK: - How it does it

    private var track: MovieTrack? { language.flatMap { i in media.flatMap { $0.sounds.indices.contains(i) ? $0.sounds[i] : nil } } }

    private func go(to t: Double, isExact: Bool) {
        next = (min(max(t, 0), max(duration, 0)), isExact)
        guard status == .ready else { return }
        time = next?.time ?? 0; isAtEnd = false
        look()
        if moving != nil { return }
        stop()
        moving = Task {
            // However fast somebody asks for other places: each picture that was begun is shown, and then it goes to the last place.
            while let (t, isExact) = next { next = nil; await move(to: t, isExact: isExact) }
            moving = nil
            if isPlaying { run() }
        }
    }
    private func move(to t: Double, isExact: Bool) async {
        guard let media else { return }
        pictures?.cancel()
        reel.clear()
        await pictures?.value
        await silence()
        reel.clear()
        reel.setClock(t, at: Clock.uptime, rate: 0)
        let arrived = Gate()
        pictures = Task { [reel, isEndless] in await media.show(on: reel, from: t, isExact: isExact, isEndless: isEndless, arrived: arrived) }
        if isExact { fill(from: t) }
        await arrived.pass()
        moment += 1
    }

    /// Ends the sound, and forgets what waits.
    private func silence() async {
        sound?.cancel()
        await sound?.value
        sound = nil
        speaker?.clear()
    }
    private func fill(from t: Double) {
        guard let media, let speaker else { return }
        heard = (Double(speaker.written), t)
        sound = Task { [isOn, isEndless, track, speed] in await media.play(track, on: speaker, from: t, speed: speed, isPlaying: isOn, isEndless: isEndless) }
    }
    /// Begins the sound anew where it is, with another speed or language. The pictures go on.
    private func changeSound(isOther: Bool = false) {
        guard status == .ready, moving == nil else { return }
        let t = reel.time(at: Clock.uptime)
        stop()
        moving = Task {
            await silence()
            if isOther { makeSpeaker() }
            fill(from: t)
            moving = nil
            if let next { go(to: next.time, isExact: next.isExact) } else if isPlaying { run() }
        }
    }

    /// Lets the clock go.
    private func run() {
        isOn.open()
        clock?.cancel()
        // Without sound, it goes by the time of the computer.
        let begin = Clock.uptime, speed = speed
        if let speaker { Self.willBeHeard(); if !speaker.play() { self.speaker = nil } }
        if speaker == nil { reel.setClock(reel.time(at: begin), at: begin, rate: speed) }
        let loose = Loose(player: self)
        clock = Task {
            var isSet = false
            while !Task.isCancelled {
                guard let wait = loose.player?.follow(since: begin, &isSet) else { return }
                _ = await Executors.sleep(nanoseconds: wait)
            }
        }
    }
    /// Brings the clock up to date with what is heard. Returns how long that is good for, in billionths of a second.
    private func follow(since begin: Double, _ isSet: inout Bool) -> UInt64 {
        let now = Clock.uptime
        guard let speaker else { tick(); return 100_000_000 }
        if let h = speaker.heard, h.uptime > begin, now - h.uptime < 0.3 {
            let t = heard.time + (h.sample - heard.sample) / speaker.rate * speed, off = t - reel.time(at: h.uptime)
            // Clocks of sound and of the computer drift apart so slowly that nobody sees it when that is made up for.
            reel.setClock(!isSet || abs(off) > 0.05 ? t : t - off * 0.8, at: h.uptime, rate: speed)
            isSet = true
        } else if !isSet, now - begin > 0.5 { reel.setClock(reel.time(at: now), at: now, rate: speed); isSet = true }
        if isSet { tick() }
        return isSet ? 100_000_000 : 4_000_000
    }
    private func stop() {
        clock?.cancel(); clock = nil
        let now = Clock.uptime
        reel.setClock(reel.time(at: now), at: now, rate: 0)
        isOn.close()
        guard let speaker else { return }
        speaker.pause()
        // The thread for sound costs something as long as it runs.
        Task { [isOn] in _ = await Executors.sleep(nanoseconds: 100_000_000); if !isOn.isOpen { speaker.rest() } }
    }
    /// Tells others where it is.
    private func tick() {
        let t = reel.time(at: Clock.uptime)
        if isEndless.isOpen, duration > 0 { time = max(t, 0).truncatingRemainder(dividingBy: duration) } else {
            time = min(max(t, 0), duration)
            if t >= duration { isPlaying = false; isAtEnd = true; stop() }
        }
        look()
    }
    /// Finds what is said now.
    private func look() {
        let t = time
        caption = captionLanguage == nil ? "" : captions.filter { $0.start <= t && t < $0.end }.map { $0.text }.joined(separator: "\n")
    }
}
