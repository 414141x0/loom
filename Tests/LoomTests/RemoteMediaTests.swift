// Pictures and films from somewhere else.

import Foundation
import ImageCodecs
import Loom
@testable import LoomMedia
import LoomSystem
import Raster
import Synchronization
import Testing

/// A server that counts how often it is asked, and how much is on its way at the same time.
private final class Server: Sendable {
    struct Log { var asked: [String] = [], now = 0, most = 0, isDown = false }
    let log = Mutex(Log())
    let file: [UInt8]
    init(_ file: [UInt8]) { self.file = file }

    func get(_ url: String) async -> [UInt8]? {
        log.withLock { $0.asked.append(url); $0.now += 1; $0.most = max($0.most, $0.now) }
        try? await Task.sleep(for: .milliseconds(5))
        return log.withLock { $0.now -= 1; return $0.isDown ? nil : file }
    }
}
@MainActor private func wait(_ isDone: () -> Bool) async throws { for _ in 0..<1000 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }; #expect(isDone()) }

@MainActor @Suite struct RemoteMediaTests {
    private let square = PNG.encode(Bitmap(width: 64, height: 64))

    @Test func `each is asked for once, and only a few at the same time`() async throws {
        let server = Server(square), media = RemoteMedia(atOnce: 3) { url, _ in await server.get(url) }
        let all = (0..<12).compactMap { media.photo("\($0)") }
        #expect(media.photo("3") === all[3] && media.photo("") == nil)
        try await wait { all.allSatisfy { $0.photo?.frames.first?.width == 64 } }
        server.log.withLock { #expect($0.asked.count == 12 && $0.most == 3) }
    }
    @Test func `what wasn't seen for longest is forgotten`() async throws {
        // There is room for three.
        let server = Server(square), media = RemoteMedia(photoBytes: 3 * 64 * 64 * 4, atOnce: 1) { url, _ in await server.get(url) }
        for name in ["a", "b", "c"] { let p = try #require(media.photo(name)); try await wait { p.photo != nil } }
        _ = media.photo("a")
        let d = try #require(media.photo("d"))
        try await wait { d.photo != nil }
        #expect(media.photo("a")?.photo != nil && media.photo("c")?.photo != nil && media.photo("b")?.photo == nil)
    }
    @Test func `what couldn't be had can be tried again`() async throws {
        let server = Server(square), media = RemoteMedia { url, _ in await server.get(url) }
        server.log.withLock { $0.isDown = true }
        let p = try #require(media.photo("a"))
        try await wait { p.hasFailed }
        server.log.withLock { $0.isDown = false }
        media.retry(p)
        try await wait { p.photo != nil }
        #expect(!p.hasFailed)
    }
    @Test func `a film is loaded when somebody wants it, and only one is heard`() async throws {
        let url = try #require(Bundle.module.url(forResource: "steps", withExtension: "mp4", subdirectory: "Files")), film = try #require(Files.read(url.path))
        let server = Server(film), media = RemoteMedia { url, _ in await server.get(url) }
        let a = try #require(media.clip("a")), b = try #require(media.clip("b"))
        #expect(server.log.withLock { $0.asked.isEmpty })
        media.play(a, loops: true); media.play(a, loops: true)
        try await wait { a.ready?.isPlaying == true }
        media.play(b, loops: true)
        try await wait { b.ready?.isPlaying == true }
        #expect(a.player?.isPlaying == false && server.log.withLock { $0.asked == ["a", "b"] })
        media.pause()
        #expect(b.player?.isPlaying == false)
    }
    @Test func `a picture that moves has all its frames, unless that is too much`() async throws {
        // One by one pixel, twice, for no time at all.
        let frame: [UInt8] = [0x21, 0xF9, 4, 0, 0, 0, 0, 0, 0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 1, 0]
        let gif = Array("GIF89a".utf8) + [1, 0, 1, 0, 0x80, 0, 0, 0, 0, 0, 255, 255, 255] + frame + frame + [0x3B]
        let all = try #require(await MovingPhoto.decoded(gif))
        #expect(all.isMoving && all.delays == [0.1, 0.1] && all.bytes == 8)
        #expect(await MovingPhoto.decoded(gif, maxBytes: 4)?.isMoving == false)
        #expect(await MovingPhoto.decoded([1, 2, 3]) == nil)
    }
}
