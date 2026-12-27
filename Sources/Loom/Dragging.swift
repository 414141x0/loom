// Loom/Dragging.swift
// How fast fingers are, and what is in their hands.

import LoomFoundation
import LoomLayout

/// A movement of a finger or a pressed pointer. Lengths are in points, and speeds in points a second.
///
/// What a view does with it is up to it. Two things come by themselves: what is held stays under the finger whatever its
/// `animation` is, and when it is let go it goes on as fast as the finger was. So this is all that it takes to throw something:
///
///     @State private var pull = SIMD2<Float>.zero
///
///     Card()
///         .onDrag { pull = $0.isOver ? .zero : $0.translation }
///         .offset(pull)
///         .animation(.snappy)
public struct Drag: BitwiseCopyable, Sendable {
    public enum Phase: UInt8, BitwiseCopyable, Sendable {
        case began, moved, ended
        /// The person has pressed escape, or the system has taken the finger for something else. Whatever the drag has written into cells is
        /// put back as it was: only what it has done elsewhere is left to do.
        case cancelled
    }
    public var phase: Phase
    /// Where it is, from the corner of the element, and how large that is.
    public var x: Float, y: Float, width: Float, height: Float
    /// How far it is from where it began.
    public var dx: Float, dy: Float
    /// How fast it is. A finger that has rested before it lets go isn't.
    public var vx: Float = 0, vy: Float = 0

    public var translation: SIMD2<Float> { SIMD2(dx, dy) }
    public var velocity: SIMD2<Float> { SIMD2(vx, vy) }
    public var size: SIMD2<Float> { SIMD2(width, height) }
    /// Whether there is no finger any more.
    public var isOver: Bool { phase == .ended || phase == .cancelled }
    /// How far it would be from where it began once it came to rest, if it were let go now and went on as what scrolls does.
    /// Go by this to find out where somebody wants something to be: a short flick is enough then.
    public var predictedTranslation: SIMD2<Float> { translation + velocity * Float(Drag.friction) }
    /// For how many seconds something would go on if it kept its speed, instead of getting slower.
    static let friction = 0.325
}

/// Where a finger was in the last tenth of a second, and how fast that makes it.
package struct Track {
    private var places = InlineArray<16, SIMD2<Float>>(repeating: .zero), times = InlineArray<16, Double>(repeating: -.infinity)
    private var next = 0

    package init(at p: SIMD2<Float> = .zero, _ time: Double = -.infinity) { add(p, at: time) }
    package mutating func add(_ p: SIMD2<Float>, at time: Double) {
        // Events that come at the same time are one.
        let last = (next &+ 15) & 15
        if time - times[last] < 0.002 { places[last] = p; return }
        places[next] = p; times[next] = time
        next = (next &+ 1) & 15
    }
    /// The slope of the line that is nearest to where it was. What is longer ago counts less, and what is a tenth of a second ago not at all.
    package var speed: SIMD2<Float> {
        let last = (next &+ 15) & 15, now = times[last], from = places[last]
        var n = 0.0, t = 0.0, tt = 0.0, p = SIMD2<Double>.zero, tp = SIMD2<Double>.zero
        for i in places.indices {
            let age = now - times[i], w = 1 - age * 10
            guard w > 0 else { continue }
            let d = SIMD2<Double>(places[i] - from)
            n += w; t -= w * age; tt += w * age * age; p += d * w; tp -= d * (w * age)
        }
        let k = n * tt - t * t
        return k > 1e-9 ? SIMD2<Float>((tp * n - p * t) / k) : .zero
    }
}

/// What a finger holds. That is the nearest element around what it has pressed that can move.
struct Grip {
    enum Phase { case taken, held, free }
    let node: NodeID
    var phase = Phase.taken
    /// How fast it was when it was let go, and where it was.
    var speed = SIMD2<Float>(0, 0), pose = SIMD2<Float>(0, 0)
}

extension Tree {
    /// Takes something into the hand. If it is on its way, it stops there.
    mutating func take(_ pressed: Int32, at time: Double) {
        func moves(_ n: Int32) -> Bool { nodes[n].motion != nil && spaces[n]?.isWhole == true }
        var n = pressed
        while n >= 0, !moves(n) { n = nodes[n].flags.contains(.isOverlay) ? -1 : boxes[n].parent }
        if n < 0 {
            // Or what moves is all there is in it.
            n = boxes[pressed].first
            while n >= 0, !moves(n) { n = boxes[n].next < 0 ? boxes[n].first : -1 }
        }
        grip = n < 0 ? nil : Grip(node: id(n))
        if n >= 0 { animate(n) { $0.x.stop(at: time); $0.y.stop(at: time) } }
    }
    /// Lets it go. What becomes of it is known once everything has been made again.
    mutating func release(speed: SIMD2<Float>) {
        guard let g = grip, g.phase != .free else { return }
        guard isAlive(g.node), let p = spaces[g.node.index]?.place else { grip = nil; return }
        grip?.phase = .free; grip?.speed = speed; grip?.pose = SIMD2(p.pose.x, p.pose.y)
        needsSpaces = true
    }
    /// Whether a finger holds an element, or has just let it go.
    func isInHand(_ n: Int32) -> Bool { grip.map { $0.node == id(n) } ?? false }
}

extension DisplayList {
    /// Sends what was let go to where it belongs now, as fast as the finger was. If it is there already, it stays.
    mutating func startThrow(_ tree: inout Tree) {
        guard let g = tree.grip, g.phase == .free else { return }
        tree.grip = nil
        let n = g.node.index, time = view.time, isCalm = isCalm
        guard tree.isAlive(g.node), let p = tree.spaces[n]?.place else { return }
        let from = tree.boxes.moved.contains(n) ? SIMD2<Float>(traces[n].place) / view.scale - tree.boxes[n].origin : .zero
        let way = from + g.pose - SIMD2(p.pose.x, p.pose.y) + SIMD2(p.x.at(time).value, p.y.at(time).value)
        let a = tree.nodes[n].motion ?? .none, isThere = isCalm || way == .zero
        tree.animate(n) { p in
            p.x = isThere ? .none : Motion(a, from: way.x, speed: g.speed.x, at: time)
            p.y = isThere ? .none : Motion(a, from: way.y, speed: g.speed.y, at: time)
        }
    }
}
