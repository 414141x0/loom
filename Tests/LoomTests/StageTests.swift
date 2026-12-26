#if canImport(AppKit)
import AppKit
import Loom
@testable import LoomApple
import LoomFlow
import Testing

/// What the painter does while the main thread does something else. It needs a screen, but no window.
@MainActor @Suite(.serialized, .enabled(if: NSScreen.main != nil)) struct StageTests {
    /// Shows an interface until something in it moves.
    private func show(_ body: @escaping (inout UI) -> Void) async throws -> Surface {
        let surface = Surface(Cell(.light), body), screen = try #require(NSScreen.main)
        surface.show(with: screen.displayLink(target: surface.stage, selector: #selector(Stage.frame)))
        surface.resize(width: 300, height: 200, scale: 2)
        for _ in 0..<200 where surface.frames == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(surface.frames > 0)
        return surface
    }

    @Test func `what moves goes on moving while the main thread is busy`() async throws {
        let far = Cell(false)
        let surface = try await show { ui in ui.column(Style.size(20, 20).fill(.black).offset(ui[far] ? 200 : 0, 0).moves(.linear(duration: 2))) { _ in } }
        surface.with { ui in ui.edit { $0[far] = true } }
        try await Task.sleep(for: .milliseconds(100))
        // Nothing else can happen on this thread now, as when a program works out something large.
        let before = surface.frames, end = ContinuousClock.now + .milliseconds(500)
        while ContinuousClock.now < end {}
        let painted = surface.frames - before
        surface.show(with: nil)
        #expect(painted > 20, "\(painted) frames in half a second")
    }

    @Test func `when nothing moves, nothing is painted`() async throws {
        let n = Cell(0)
        let surface = try await show { ui in ui.text("\(ui[n])") }
        try await Task.sleep(for: .milliseconds(300))
        let before = surface.frames
        try await Task.sleep(for: .milliseconds(300))
        #expect(surface.frames == before)
        // And it wakes up when there is something new.
        surface.with { ui in ui.edit { $0[n] = 1 } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(surface.frames > before)
        surface.show(with: nil)
    }
}
#endif
