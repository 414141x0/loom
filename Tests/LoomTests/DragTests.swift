import FontLayout
@testable import GalleryPages
@testable import Loom
import LoomFlow
@testable import LoomViews
import Testing

@MainActor private final class Desk {
    @Shared var corner = Alignment.topLeading
    @Shared var pull = SIMD2<Float>.zero
    var drags: [Drag] = []
}
/// A card that can be thrown into a corner.
private struct Thrown: View {
    let desk: Desk, animation: Animation
    var body: some View {
        GeometryReader { room in
            Text("Card").frame(width: 100, height: 60)
                .onDrag { d in
                    desk.drags.append(d)
                    desk.pull = d.isOver ? .zero : d.translation
                    if d.phase == .ended { desk.corner = room.nearest(to: d, from: desk.corner, among: .corners) }
                }
                .accessibilityLabel("Card")
                .offset(desk.pull)
                .animation(animation)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: desk.corner)
        }
    }
}
extension UI {
    /// Where the only thing that moves is seen, and how fast it is there.
    fileprivate func seen(at t: Double) -> (place: SIMD2<Float>, speed: SIMD2<Float>) {
        for slot in tree.spaces.allSlots {
            let n = tree.spaces.element(at: slot)
            guard n >= 0, tree.nodes[n].motion != nil, let p = tree.spaces[slot: slot]?.place else { continue }
            let f = tree.frame(of: n), x = p.x.at(t), y = p.y.at(t)
            return (SIMD2(f.x + x.value, f.y + y.value), SIMD2(x.speed, y.speed))
        }
        return (SIMD2(-1, -1), .zero)
    }
    fileprivate mutating func at(_ time: Double) { update(width: 600, height: 400, scale: 2, time: time) }
}
private func near(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ e: Float = 0.6) -> Bool { let d = a - b; return d.x.magnitude < e && d.y.magnitude < e }

@MainActor struct DragTests {
    private func interface(_ d: Desk, _ a: Animation = .snappy) -> UI {
        var ui = UI(fonts: fonts) { ui in ui.show { Thrown(desk: d, animation: a) } }
        ui.settle(600); ui.at(10)
        return ui
    }

    @Test func `the speed of a finger is what it was at last`() {
        var t = Track(at: SIMD2(0, 0), 5)
        for i in 1...40 { t.add(SIMD2(Float(i) * 5, Float(i) * -2), at: 5 + Double(i) / 200) }
        #expect(near(t.speed, SIMD2(1000, -400), 1))
        // One that has rested isn't fast, and one that has come back goes the other way.
        for i in 1...6 { t.add(SIMD2(200 - Float(i) * 20, -80), at: 5.4 + Double(i) / 60) }
        #expect(near(t.speed, SIMD2(-1200, 0), 1))
        t.add(SIMD2(80, -80), at: 6)
        #expect(t.speed == .zero)
        #expect(Track().speed == .zero && Track(at: SIMD2(3, 3), 1).speed == .zero)
    }

    @Test func `what is held is under the finger, whatever its animation is`() {
        var ui = interface(Desk(), .spring(duration: 2))
        ui.pointer(.down, x: 50, y: 30)
        for i in 1...20 {
            ui.pointer(.moved, x: 50 + Float(i) * 9, y: 30 + Float(i) * 4); ui.at(10 + Double(i) / 120)
            #expect(near(ui.seen(at: ui.time).place, SIMD2(Float(i) * 9, Float(i) * 4)))
        }
    }

    @Test func `what is thrown goes on as fast as it was, to where it would have come to rest`() {
        let d = Desk()
        var ui = interface(d)
        ui.pointer(.down, x: 50, y: 30)
        for i in 1...10 { ui.at(10 + Double(i) / 100); ui.pointer(.moved, x: 50 + Float(i) * 10, y: 30) }
        let before = ui.seen(at: ui.time).place
        ui.pointer(.up, x: 150, y: 30); ui.at(10.1)
        // It has only covered 100 of 500 points, but was on its way.
        #expect(d.corner == .topTrailing)
        #expect(near(before, SIMD2(90, 0)) && near(ui.seen(at: 10.1).place, SIMD2(100, 0)))
        #expect(near(ui.seen(at: 10.1).speed, SIMD2(1000, 0), 15))
        #expect(near(ui.seen(at: 13).place, SIMD2(500, 0)))
        #expect(((d.drags.last?.vx ?? 0) - 1000).magnitude < 15 && d.drags.last?.phase == .ended)
    }

    @Test func `who rests before letting go doesn't throw`() {
        let d = Desk()
        var ui = interface(d)
        ui.pointer(.down, x: 50, y: 30)
        for i in 1...10 { ui.at(10 + Double(i) / 100); ui.pointer(.moved, x: 50 + Float(i) * 10, y: 30) }
        ui.at(10.5); ui.pointer(.up, x: 150, y: 30); ui.at(10.5)
        #expect(d.corner == .topLeading)
        #expect(ui.seen(at: 10.5).speed == .zero && near(ui.seen(at: 13).place, .zero))
    }

    @Test func `it can be caught on its way, and goes on when it is let go`() {
        let d = Desk()
        var ui = interface(d, .spring(duration: 1))
        d.corner = .bottomTrailing
        ui.at(11); ui.at(11.2)
        let p = ui.seen(at: 11.2).place
        #expect(p.x > 20 && p.x < 480)
        // It rests under the finger, and follows it from there.
        ui.pointer(.down, x: 590, y: 390); ui.at(11.2); ui.at(11.6)
        #expect(near(ui.seen(at: 11.6).place, p))
        ui.pointer(.moved, x: 580, y: 385); ui.at(11.7)
        #expect(near(ui.seen(at: 11.7).place, p - SIMD2(10, 5)))
        ui.at(12.5); ui.pointer(.up, x: 580, y: 385); ui.at(12.5)
        #expect(near(ui.seen(at: 12.5).place, p - SIMD2(10, 5)))
        #expect(near(ui.seen(at: 16).place, SIMD2(500, 340)))
    }

    @Test func `escape brings it back without a throw`() {
        let d = Desk()
        var ui = interface(d)
        ui.pointer(.down, x: 50, y: 30)
        for i in 1...10 { ui.at(10 + Double(i) / 100); ui.pointer(.moved, x: 50 + Float(i) * 20, y: 30) }
        ui.key(KeyChord(.escape)); ui.at(10.11)
        #expect(d.corner == .topLeading && d.pull == .zero)
        #expect(near(ui.seen(at: 10.11).place, SIMD2(200, 0), 21) && ui.seen(at: 10.11).speed.x <= 0)
        #expect(near(ui.seen(at: 13).place, .zero))
    }

    @Test func `cards at the same anchor spread, and one that is thrown finds another`() {
        var ui = UI(fonts: fonts) { ui in ui.show { AnchorsPage() } }
        ui.settle(600); ui.at(10)
        func card(_ i: Int) -> UI.Frame { ui.outline().elements.first { $0.label == "Card \(i)" }?.frame ?? UI.Frame(x: 0, y: 0, width: 0, height: 0) }
        #expect(card(3).x > card(2).x && card(2).x > card(1).x && card(3).y > card(2).y)
        let a = card(3), x = a.x + 100, y = a.y + 60
        ui.pointer(.down, x: x, y: y)
        for i in 1...10 { ui.at(10 + Double(i) / 100); ui.pointer(.moved, x: x - Float(i) * 12, y: y) }
        ui.pointer(.up, x: x - 120, y: y); ui.at(10.11); ui.at(13)
        #expect(card(3).x < 30 && (card(3).y - a.y).magnitude < 2)
        // The next one is in front now, where that one was.
        #expect(near(SIMD2(card(2).x, card(2).y), SIMD2(a.x, a.y), 1))
    }
}
