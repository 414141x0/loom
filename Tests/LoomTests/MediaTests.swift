// Films in an interface: which picture is seen when, and what a player does.

import Film
import Foundation
import GPU
import GPUMetal
import Loom
import LoomGPU
import LoomLight
@testable import LoomMedia
import LoomSystem
import LoomViews
import Sound
import Testing

/// Ten pictures a second, and each a bit brighter than the one before. Made with a common program.
private func path() throws -> String { try #require(Bundle.module.url(forResource: "steps", withExtension: "mp4", subdirectory: "Files")).path }
private func film() throws -> [UInt8] { try #require(Files.read(path())) }
private func pictures() throws -> [Film.Picture] {
    var f = try FilmReader(film()), all: [Film.Picture] = []
    while let p = try f.next() { all.append(p) }
    return all
}

@Suite struct ReelTests {
    @Test func `the picture is the one of the time`() async throws {
        let all = try pictures(), r = Reel(ahead: 4)
        for i in 0..<4 { #expect(await r.add(all[i], at: Double(i) / 10, now: { 0 })) }
        r.setClock(0, at: 100, rate: 1)
        #expect(r.picture(at: 100)?.number == 1 && r.picture(at: 100.05)?.number == 1)
        // What nobody has seen in time is left out.
        #expect(r.picture(at: 100.25)?.number == 3)
        r.setClock(0.25, at: 101, rate: 0)
        #expect(r.picture(at: 200)?.number == 3)
    }
    @Test func `who makes pictures waits until there is room, and hears when it is too late`() async throws {
        let all = try pictures(), r = Reel(ahead: 2)
        for i in 0..<2 { #expect(await r.add(all[i], at: Double(i) / 10, now: { 0 })) }
        r.setClock(0, at: 0, rate: 1)
        async let more = r.add(all[2], at: 0.2, now: { 0 })
        try await Task.sleep(for: .milliseconds(20))
        #expect(r.picture(at: 0)?.number == 1)
        #expect(await more)
        _ = r.picture(at: 5)
        #expect(await r.add(all[4], at: 0.4, now: { 5 }) == false)
        // After a jump, the first one is shown at any time.
        r.clear()
        #expect(await r.add(all[5], at: 0.5, now: { 5 }))
        let number = r.picture(at: 5)?.number
        #expect(number != nil && number != 1)
    }
    @Test func `who is cancelled doesn't wait`() async throws {
        let all = try pictures(), r = Reel(ahead: 1)
        #expect(await r.add(all[0], at: 0, now: { 0 }))
        let t = Task { await r.add(all[1], at: 1, now: { 0 }) }
        try await Task.sleep(for: .milliseconds(10))
        t.cancel()
        _ = await t.value
    }
}

@Suite(.serialized) @MainActor struct PlayerTests {
    private func wait(_ seconds: Double = 60, until isDone: () -> Bool) async throws { let end = Clock.uptime + seconds; while !isDone(), Clock.uptime < end { try await Task.sleep(for: .milliseconds(5)) } }

    /// How bright the middle of a picture is.
    private nonisolated func shade(_ p: Film.Picture) -> Int { Int(p.brightness[p.width * (p.height / 2) + p.width / 2]) }

    /// - Parameter isRead: Whether the file is in memory, or read as it is needed.
    @Test(arguments: [true, false]) func `it goes where it is told to`(isRead: Bool) async throws {
        let all = try pictures().map(shade), p = isRead ? Player(try film()) : Player(path: try path())
        try await wait { p.moment > 0 }
        #expect(p.status == .ready && abs(p.duration - 3) < 0.01 && p.size == SIMD2(64, 48))
        for t in [1.24, 0.0, 2.95, 1.7] {
            let before = p.moment
            p.seek(to: t)
            try await wait { p.moment > before }
            let seen = try #require(p.reel.picture(at: Clock.uptime)?.picture)
            #expect(shade(seen) == all[Int(t * 10 + 1e-6)] && p.time == t)
        }
        // However many are asked for, the last one is where it ends.
        for i in 0..<30 { p.scrub(to: Double(i) / 10) }
        try await wait { p.reel.picture(at: Clock.uptime).map { shade($0.picture) } == all[29] }
        #expect(p.reel.picture(at: Clock.uptime).map { shade($0.picture) } == all[29])
    }
    @concurrent private func looks(at reel: Reel, for seconds: Double) async throws -> Set<Int> {
        var seen: Set<Int> = []
        let end = Clock.uptime + seconds
        while Clock.uptime < end { if let s = reel.picture(at: Clock.uptime) { seen.insert(shade(s.picture)) }; try await Task.sleep(for: .milliseconds(5)) }
        return seen
    }
    @Test func `it plays to the end and begins again`() async throws {
        let all = try pictures().map(shade), p = Player(try film())
        try await wait { p.moment > 0 }
        p.seek(to: 2.3); p.play()
        // As the painter does, from a thread of its own: other tests keep the main one busy.
        async let looks = looks(at: p.reel, for: 1)
        try await wait { p.isAtEnd }
        let seen = try await looks
        #expect(p.isAtEnd && !p.isPlaying && p.time == p.duration)
        #expect(seen.isSuperset(of: all[23...]) && seen.count <= 9)
        p.play()
        try await wait { p.time > 0 && p.time < 1 }
        #expect(p.isPlaying && p.time < 1)
        p.pause()
        let t = p.time
        try await Task.sleep(for: .milliseconds(150))
        #expect(p.time == t)
    }
    @Test func `it goes on without end if it is to`() async throws {
        let p = Player(try film(), loops: true)
        try await wait { p.moment > 0 }
        p.setSpeed(4); p.seek(to: 2.5); p.play()
        var rounds = 0, last = 2.5
        // Whoever paints takes the pictures. Without anybody who does, none are made.
        try await wait(20) { _ = p.reel.picture(at: Clock.uptime); if p.time < last - 1 { rounds += 1 }; last = p.time; return rounds == 2 }
        #expect(rounds == 2 && p.isPlaying)
    }
    @Test func `what can't be played says so`() async throws {
        let p = Player([1, 2, 3])
        try await wait { p.status != .loading }
        #expect(p.status == .failed)
    }
    @Test func `sound alone plays as well`() async throws {
        let s = Samples(rate: 8000, channels: 1, values: [Float](repeating: 0, count: 4000)), p = Player(s.wav(), captions: nil)
        try await wait { p.moment > 0 }
        #expect(p.status == .ready && p.duration == 0.5)
        p.play()
        try await wait { p.isAtEnd }
        #expect(p.isAtEnd)
    }

    @Test func `the picture is painted in its colours`() async throws {
        guard let gpu = try? MetalDevice() else { return }
        let p = Player(try film())
        try await wait { p.moment > 0 }
        p.seek(to: 1)
        try await wait { p.moment > 1 }
        var ui = UI(fonts: fonts) { $0.show { VideoPlayer(p, label: "Steps").controls(false).scaledToFill() } }
        _ = ui.update(width: 128, height: 128, scale: 1, time: 0)
        _ = ui.update(width: 128, height: 128, scale: 1, time: 1)
        var renderer = try Renderer(gpu, target: .rgba8), d = Delivery()
        ui.display.hand(over: &d)
        try renderer.take(&d)
        let isNew = renderer.hasNewPicture(at: 1), isPlaying = renderer.isPlaying
        #expect(isNew && !isPlaying)
        let frame = try renderer.draw(at: 1, width: 128, height: 128), target = try gpu.makeTexture(width: 128, height: 128, format: .rgba8)
        let pixels = try gpu.render(frame.draws, to: target, clearColor: .zero)
        let isStillNew = renderer.hasNewPicture(at: 1)
        #expect(!isStillNew)
        let want = try #require(p.reel.picture(at: 1)).picture, colors = want.pixels(), at = (want.width * (want.height / 2) + want.width / 2) * 4
        for k in 0..<3 { #expect(abs(Int(pixels[(128 * 64 + 64) * 4 + k]) - Int(colors[at + k])) <= 2) }
    }
}
