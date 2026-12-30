// LoomMedia/Remote.swift
// Pictures and films from somewhere else, for as long as somebody looks at them.

import FontGraphics
import ImageCodecs
public import Loom
import LoomFlow
public import LoomViews
import Raster
import _Concurrency

/// A picture, which may move.
public nonisolated struct MovingPhoto: Sendable {
    /// At least one.
    public let frames: [Photo]
    /// How many seconds each is seen.
    public let delays: [Double]

    public init(_ photo: Photo) { frames = [photo]; delays = [0] }
    private init(_ frames: [Photo], _ delays: [Double]) { self.frames = frames; self.delays = delays }

    public var isMoving: Bool { frames.count > 1 }
    /// How much memory it takes.
    public var bytes: Int { frames.reduce(0) { $0 + $1.width * $1.height * 4 } }

    /// Reads what is in a file, on several cores if that helps.
    ///
    /// GIF and WebP can move. Where that would take more than `maxBytes`, it is the first picture only: some GIFs would be gigabytes.
    @concurrent public static func decoded(_ data: [UInt8], maxBytes: Int = 48 << 20) async -> MovingPhoto? {
        let start = data.prefix(4)
        if start.elementsEqual("GIF8".utf8), let gif = try? GIF(data.span), let all = moving(gif.infos, maxBytes, { try? gif.frame($0, data.span) }) { return all }
        if start.elementsEqual("RIFF".utf8), let webp = try? WebP(data.span), let all = moving(webp.infos, maxBytes, { try? webp.frame($0, data.span) }) { return all }
        return await Photo.decoded(data).map { MovingPhoto($0) }
    }
    private static func moving(_ infos: [ImageInfo], _ maxBytes: Int, _ frame: (Int) -> Bitmap?) -> MovingPhoto? {
        guard infos.count > 1, let first = frame(0), first.width * first.height * 4 * infos.count <= maxBytes else { return nil }
        var frames = [Photo(first)]
        for i in 1..<infos.count { if let f = frame(i) { frames.append(Photo(f)) } else { return nil } }
        // As browsers do: what is given no time, or next to none, is seen for a tenth of a second.
        return MovingPhoto(frames, infos.map { max($0.delay ?? 0, 0) }.map { $0 < 0.015 ? 0.1 : $0 })
    }
}

/// Shows a picture that may move. It stands still for those who like less motion.
public struct MovingImage: View {
    let photo: MovingPhoto, label: String, fills: Bool, plays: Bool
    @State private var i = 0
    @Environment({ $0.prefersLessMotion }) private var isCalm

    /// - Parameters:
    ///   - fills: Whether it covers all its room, or is seen as a whole.
    ///   - plays: Whether it moves, if it can.
    public init(_ photo: MovingPhoto, label: String, fills: Bool = true, plays: Bool = true) { self.photo = photo; self.label = label; self.fills = fills; self.plays = plays }

    public var body: some View {
        let n = min(i, photo.frames.count - 1), picture = Image(photo.frames[n], label: label)
        Group { if fills { picture.scaledToFill() } else { picture.scaledToFit() } }
            .after(photo.isMoving && plays && !isCalm ? photo.delays[n] : nil, id: i) { i = (n + 1) % photo.frames.count }
    }
}

/// A picture that comes from somewhere else. Views that read it are made again when it is there.
public final class RemotePhoto {
    public let url: String
    @Shared public fileprivate(set) var photo: MovingPhoto?
    @Shared public fileprivate(set) var hasFailed = false

    fileprivate init(_ url: String) { self.url = url }
}

/// A film or a sound that comes from somewhere else, once somebody wants it.
public final class RemoteClip {
    public let url: String
    @Shared public fileprivate(set) var player: Player?
    @Shared public fileprivate(set) var isLoading = false
    @Shared fileprivate var isMissing = false

    fileprivate init(_ url: String) { self.url = url }
    /// What plays it, if it can be played now.
    public var ready: Player? { player?.status == .ready ? player : nil }
    public var hasFailed: Bool { isMissing || player?.status == .failed }
}

/// Pictures, films and sounds from somewhere else.
///
/// ```swift
/// let media = RemoteMedia { url, most in await client.download(url, maxBytes: most) }
///
/// if let photo = media.photo(post.picture)?.photo { MovingImage(photo, label: post.title) }
/// ```
///
/// You say how to get them. It gets a few at a time, each only once, and forgets those that weren't seen for longest when they need too much memory.
public final class RemoteMedia {
    /// Gets what is at an address, or nothing if it isn't there or is larger than so many bytes.
    public typealias Source = @Sendable (_ url: String, _ maxBytes: Int) async -> [UInt8]?

    private let source: Source
    private var photos: Recent<RemotePhoto>, clips: Recent<RemoteClip>, waiting: [RemotePhoto] = [], running = 0
    private let atOnce: Int

    /// - Parameters:
    ///   - photoBytes: How much memory pictures may take.
    ///   - clipBytes: How much memory films and sounds may take.
    ///   - atOnce: How many pictures are on their way at the same time. If your source waits without giving its thread back, leave some to others.
    public init(photoBytes: Int = 160 << 20, clipBytes: Int = 96 << 20, atOnce: Int = 5, _ source: @escaping Source) {
        photos = Recent(most: photoBytes); clips = Recent(most: clipBytes)
        self.atOnce = atOnce; self.source = source
    }

    /// A picture, which is on its way from now on.
    /// - Parameter isNext: Whether it goes before all others, since somebody waits for this one.
    public func photo(_ url: String, isNext: Bool = false) -> RemotePhoto? {
        if url.isEmpty { return nil }
        if let p = photos.value(url) { return p }
        let p = RemotePhoto(url)
        photos.keep(p, as: url, bytes: 0)
        wait(p, isNext)
        return p
    }
    /// Tries again to get one that couldn't be had.
    public func retry(_ p: RemotePhoto) { if p.hasFailed { p.hasFailed = false; wait(p, true) } }

    private func wait(_ p: RemotePhoto, _ isNext: Bool) {
        if isNext { waiting.insert(p, at: 0) } else { waiting.append(p) }
        work()
    }
    private func work() {
        while running < atOnce, !waiting.isEmpty {
            let p = waiting.removeFirst()
            running += 1
            Task {
                if let data = await source(p.url, 16 << 20), let photo = await MovingPhoto.decoded(data) {
                    p.photo = photo
                    photos.keep(p, as: p.url, bytes: photo.bytes)
                } else { p.hasFailed = true }
                running -= 1
                work()
            }
        }
    }

    /// A film or a sound. Nothing of it is loaded before ``play(_:loops:isMuted:)``.
    public func clip(_ url: String) -> RemoteClip? {
        if url.isEmpty { return nil }
        if let c = clips.value(url) { return c }
        let c = RemoteClip(url)
        clips.keep(c, as: url, bytes: 0)
        return c
    }
    /// Plays it, and gets it before that if it isn't there. Only one can be heard at a time.
    public func play(_ c: RemoteClip, loops: Bool = false, isMuted: Bool = false) {
        if !isMuted { pause(except: c) }
        if let p = c.player, p.status != .failed { p.setLoops(loops); p.setMuted(isMuted); p.play(); return }
        if c.isLoading { return }
        c.isLoading = true; c.isMissing = false
        Task {
            if let data = await source(c.url, 64 << 20) {
                let p = Player(data, loops: loops)
                p.setMuted(isMuted)
                c.player = p
                for gone in clips.keep(c, as: c.url, bytes: data.count) { gone.player?.pause(); gone.player = nil }
                p.play()
            } else { c.isMissing = true }
            c.isLoading = false
        }
    }
    public func pause(except c: RemoteClip? = nil) { for other in clips.values where other !== c { if other.player?.isPlaying == true { other.player?.pause() } } }
}

/// Keeps what was used last, up to a number of bytes.
private struct Recent<Value> {
    private var all: [String: (value: Value, bytes: Int, turn: Int)] = [:], turn = 0, bytes = 0
    private let most: Int

    init(most: Int) { self.most = most }

    var values: [Value] { all.values.map { $0.value } }

    mutating func value(_ key: String) -> Value? {
        guard var found = all[key] else { return nil }
        turn += 1; found.turn = turn
        all[key] = found
        return found.value
    }
    /// - Returns: What had to go for it.
    @discardableResult mutating func keep(_ value: Value, as key: String, bytes size: Int) -> [Value] {
        turn += 1
        bytes += size - (all.updateValue((value, size, turn), forKey: key)?.bytes ?? 0)
        var gone: [Value] = []
        while bytes > most, let oldest = all.filter({ $0.value.bytes > 0 && $0.key != key }).min(by: { $0.value.turn < $1.value.turn }) {
            all[oldest.key] = nil
            bytes -= oldest.value.bytes; gone.append(oldest.value.value)
        }
        return gone
    }
}
