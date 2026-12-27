// Loom/Composition.swift
// What is on the screen, as a function of time.

import LoomFoundation
import SIMDKit

/// A picture that moves by itself.
///
/// An interface says what there is, and how it gets there. From then on, nobody has to ask it any more: ``moment(at:)`` works out what
/// can be seen at any time from what is in here. So another thread can go on painting while the program is busy, and nothing stops.
public struct Composition: Sendable {
    /// All there is, in the order in which it is painted. Each instance is in a space, and moving a space moves all that is in it.
    public internal(set) var instances: [Instance.Record] = []
    /// Pixels in a point.
    public internal(set) var scale: Float = 1
    var places: [Place] = [], panes: [Pane] = [], floats: [Floating] = [], signs: [Sign?] = []
    /// Films that can be seen, each at the place that its instances name.
    public internal(set) var films: [Reel?] = []
    /// The light, kinds of glass, gradients of many colours, and the lines of symbols.
    var light: [SIMD4<Float>] = [], materials: [SIMD4<Float>] = [], meshes: [SIMD4<Float>] = [], lines: [SIMD4<Float>] = []
    /// How the picture before gives way to this one, if everything has changed at once.
    public internal(set) var wipe: Wipe?
    public init() {}

    /// The way from one light to another. The new picture grows out of the place where somebody asked for it, or shines through.
    public struct Wipe: Equatable, BitwiseCopyable, Sendable {
        let from: SIMD2<Float>?, start: Double
        init(from: SIMD2<Float>?, start: Double) { self.from = from; self.start = start }
        /// How long it takes, in seconds.
        static let duration = 0.55
        public func isDone(at time: Double) -> Bool { time - start >= Self.duration }
        /// How the old picture is seen: around which place there is a hole, how large that is, and how much of the rest there still is.
        public func state(at time: Double, width: Float, height: Float) -> (place: SIMD2<Float>, radius: Float, opacity: Float) {
            let k = Float(smooth(0, Self.duration, time - start))
            guard let from else { return (.zero, 0, 1 - k) }
            let far = pointwiseMax(from, SIMD2(width, height) - from)
            return (from, (far * far).sum().squareRoot() * k * 1.02, 1)
        }
    }

    /// Where a space is, how it moves, and what it does to what is in it.
    struct Place: Equatable, BitwiseCopyable, Sendable {
        /// The record of the space around it, or -1 if there is none here. Where it belongs there, in pixels.
        var outer: Int32 = -1, at = SIMD2<Float>(0, 0)
        /// In points.
        var size = SIMD2<Float>(0, 0), radius: Float = 0
        var clips = false, scrolls = false, isMirrored = false
        /// How far from the sides it is cut off, in points.
        var inset: Float = 0
        /// Whether shadows above and below aren't cut off, because it only scrolls to the side.
        var spills = false
        /// Around which point it grows and turns, as a part of its size.
        var pivot = SIMD2<Float>(0.5, 0.5)
        /// How much smaller it is at the edge of what it is scrolled in.
        var recedes: Float = 0
        /// How it is seen once it has arrived, and how far each part of that still is away.
        var pose = Pose(), x = Motion.none, y = Motion.none, fade = Motion.none, grow = Motion.none, turn = Motion.none, zoom = Motion.none
        /// The box it can come out of, from its own corner, and how round that is.
        var source = SIMD4<Float>(0, 0, 0, 0), sourceRadius: Float = 0
        /// How far it is scrolled, and how far that still is from where it goes.
        var scroll = SIMD2<Double>(0, 0), glide = Motion.none
        /// The pixel from which places in it are counted, so that they fit into 16 bits.
        var anchor = SIMD2<Int32>(0, 0)
        /// How far it can be scrolled, how long its bar is, and when it was scrolled last.
        var far: Double = 0, bar: Float = 0, scrolled = -10.0

        /// Whether it is something else at another time.
        func isMoving(_ t: Double) -> Bool {
            !x.isDone(t, within: 0.1) || !y.isDone(t, within: 0.1) || !fade.isDone(t, within: 0.004) || !grow.isDone(t, within: 0.001)
                || !turn.isDone(t, within: 0.0005) || !zoom.isDone(t, within: 0.001) || !glide.isDone(t, within: 0.1) || (scrolls && t - scrolled < 1.4)
        }
        /// Forgets what has arrived.
        mutating func settle(_ t: Double) {
            func rest(_ m: inout Motion, _ limit: Float) { if !m.isNone, m.curve != .held, m.isDone(t, within: limit) { m = .none } }
            rest(&x, 0.1); rest(&y, 0.1); rest(&fade, 0.004); rest(&grow, 0.001); rest(&turn, 0.0005); rest(&zoom, 0.001); rest(&glide, 0.1)
        }
        /// How far it is scrolled at a time, in points. A finger can pull it beyond its ends.
        func scroll(at t: Double) -> SIMD2<Double> {
            scroll + SIMD2(Double(pose.x + x.at(t).value), Double(pose.y + y.at(t).value + glide.at(t).value))
        }
        /// Takes another pose, at once or on the way there.
        /// - Parameter isCalm: Whether it only fades, for those who don't want things to move.
        /// - Parameter hand: What a finger that holds it does. It is the finger's then to say where it is.
        mutating func take(_ new: Pose, _ a: Animation?, isCalm: Bool = false, in hand: Grip.Phase? = nil, at time: Double) {
            func go(_ m: inout Motion, _ old: Float, _ new: Float, _ stays: Bool = false) {
                if old == new { return }
                if let a, !stays { m = m.onward(a, by: old - new, at: time) } else { m = .none }
            }
            switch hand {
            case nil: go(&x, pose.x, new.x, isCalm); go(&y, pose.y, new.y, isCalm)
            // What changes because it was taken doesn't move it away from under the finger.
            case .taken:
                x = Motion(holding: x.at(time).value + pose.x - new.x, at: time); y = Motion(holding: y.at(time).value + pose.y - new.y, at: time)
            case .held, .free: break
            }
            go(&grow, pose.scale, new.scale, isCalm)
            go(&turn, pose.turn, new.turn, isCalm); go(&zoom, pose.zoom, new.zoom, isCalm); go(&fade, pose.opacity, new.opacity)
            pose = new
        }
    }
    /// Glass that runs together with other glass. Lengths are in pixels of its space.
    struct Pane: Equatable, BitwiseCopyable, Sendable {
        /// Its space, or -1 if there is none here.
        var space: Int32 = -1, at = SIMD2<Float>(0, 0), size = SIMD2<Float>(0, 0)
        var radius: Float = 0, material: Float = 0, reach: Float = 0, cluster: Int32 = 0
    }
    /// Glass over something else than what it is in. `start` is its first instance.
    struct Floating: Equatable, BitwiseCopyable, Sendable { var start: Int, space: Int, at: SIMD2<Float>, size: SIMD2<Float> }

    // MARK: - A moment

    /// What can be seen at a time.
    public struct Moment: Sendable {
        /// Where spaces are. The first one is the window.
        var records: [SpaceRecord]
        /// For each picture of what is behind floating glass, how many instances are in it. Most of the time, there is none.
        public internal(set) var frosts: [Int] = []
        var panes: [SIMD4<Float>] = [], signs: [SIMD4<Float>] = []
        /// Whether something moves by itself, so that there has to be another frame.
        public internal(set) var isMoving = false
        /// Where the spaces of the instances are, as the shader reads them.
        public var spaceWords: [SpaceRecord.Words] { records.map { $0.words } }
    }
    public func moment(at time: Double) -> Moment {
        var m = Moment(records: [SpaceRecord](repeating: SpaceRecord(), count: places.count &* 2 &+ 1))
        var isKnown = [Bool](repeating: false, count: places.count)
        for i in places.indices { resolve(i, time, &isKnown, &m) }
        if !panes.isEmpty { m.panes = lay(m.records) }
        if !floats.isEmpty { frost(&m) }
        for s in signs {
            guard let s else { m.signs += Sign.nothing; continue }
            s.write(at: time, to: &m.signs)
            if s.isMoving(time) { m.isMoving = true }
        }
        return m
    }
    public func isMoving(at time: Double) -> Bool { wipe.map { !$0.isDone(at: time) } ?? false || places.contains { $0.outer >= 0 && $0.isMoving(time) } || signs.contains { $0?.isMoving(time) ?? false } }

    /// Everything else the shader reads, one after the other, and where each begins after the light: kinds of glass, glass that runs
    /// together, gradients, symbols, and their lines.
    public func table(_ m: Moment) -> (all: [SIMD4<Float>], starts: [UInt32]) {
        var all = light, starts: [UInt32] = []
        all.reserveCapacity(light.count + materials.count + m.panes.count + meshes.count + m.signs.count + lines.count)
        for part in [materials, m.panes, meshes, m.signs, lines] { starts.append(UInt32(all.count)); all += part }
        return (all, starts)
    }

    /// Works out where a space is, after those around it.
    private func resolve(_ i: Int, _ time: Double, _ isKnown: inout [Bool], _ m: inout Moment) {
        let p = places[i]
        if isKnown[i] || p.outer < 0 { return }
        isKnown[i] = true
        let around = Int(p.outer)
        if around > 0 { resolve((around - 1) / 2, time, &isKnown, &m) }
        if !m.isMoving, p.isMoving(time) { m.isMoving = true }
        let outer = m.records[around], spin = outer.rotation
        var r = SpaceRecord(), corner = outer.offset + spin.turned(p.at * outer.scale)
        r.scale = outer.scale; r.clip = outer.clip; r.radius = outer.radius; r.angle = outer.angle
        r.opacity = outer.opacity * min(max(p.pose.opacity + p.fade.at(time).value, 0), 1)
        let spill: Float = p.spills ? 32 : 0
        var clip = p.clips ? SIMD4(p.inset, -spill, p.size.x - p.inset, p.size.y + spill) : nil, radius = p.radius
        if !p.scrolls {
            let away = SIMD2(p.pose.x + p.x.at(time).value, p.pose.y + p.y.at(time).value) * scale
            // At rest, everything is on whole pixels. On the way, letters may be between them: that is smoother than steps.
            corner += spin.turned(away) * outer.scale
            var k = max(p.pose.scale + p.grow.at(time).value, 0), pivot = p.size * p.pivot
            let angle = (p.pose.turn + p.turn.at(time).value) * 2 * .pi, z = min(max(p.pose.zoom + p.zoom.at(time).value, 0), 1.2)
            if p.recedes != 0 {
                // What can be seen of the scrolled content is the clip.
                let seen = outer.clip, middle = corner + p.size * scale * outer.scale / 2, half = max((seen.z - seen.x) / 2, 1)
                let far = min(max((middle.x - (seen.x + seen.z) / 2).magnitude / half, 0), 1)
                k *= 1 - p.recedes * far; r.opacity *= 1 - p.recedes * far
            }
            if z > 0, p.size.x > 0 {
                // It comes out of another box: as wide as that, and cut off where that ends.
                let from = p.source, whole = SIMD4(0, 0, p.size.x, p.size.y), box = whole + (from - whole) * z
                k *= box.z / p.size.x; pivot = .zero
                corner += spin.turned(box.lowHalf * scale) * outer.scale
                clip = SIMD4(0, 0, p.size.x, box.w / max(box.z / p.size.x, 1e-3)); radius = (p.radius + (p.sourceRadius - p.radius) * z) / max(k, 1e-3)
            }
            if k != 1 || angle != 0 {
                r.scale *= k; r.angle += angle
                let at = pivot * scale * outer.scale
                corner += spin.turned(at) - r.rotation.turned(at * k)
            }
        }
        r.offset = corner
        if let clip {
            let a = corner + clip.lowHalf * scale * r.scale, b = corner + SIMD2<Float>((clip.highHalf * scale).rounded(.toNearestOrAwayFromZero)) * r.scale
            r.clip = SIMD4(max(outer.clip.x, a.x), max(outer.clip.y, a.y), min(outer.clip.z, b.x), min(outer.clip.w, b.y))
            if radius > 0 { r.radius = radius * scale * r.scale }
        }
        var bar = outer
        if p.scrolls {
            let s = p.scroll(at: time), q = SIMD2<Int32>(clamping: SIMD2<Int64>((s * Double(scale)).rounded(.toNearestOrAwayFromZero)))
            r.offset = corner - SIMD2<Float>(q &- p.anchor) * r.scale
            bar.opacity = outer.opacity * Float(min(max(1.4 - (time - p.scrolled), 0) / 0.3, 1))
            let room = p.size.y - p.bar - 4, down = p.far > 0 ? Float(min(max(s.y / p.far, 0), 1)) * room + 2 : 0
            bar.offset = (corner + SIMD2(p.isMirrored ? 2 : p.size.x - 8, down) * scale * r.scale).rounded(.toNearestOrAwayFromZero)
        }
        let n = SpaceRecord.number(ofSlot: i)
        m.records[n] = r; m.records[n &+ 1] = bar
    }

    // MARK: - Glass that runs together

    /// Works out where glass is that may run together, and what is near it: five words for each piece.
    private func lay(_ records: [SpaceRecord]) -> [SIMD4<Float>] {
        struct Laid { var frame: SIMD4<Float>, radius: Float, reach: Float }
        var all = [Laid?](repeating: nil, count: panes.count), clusters: [Int32: (members: [Int], hull: SIMD4<Float>)] = [:]
        for (i, p) in panes.enumerated() where p.space >= 0 {
            let r = records[Int(p.space)], a = r.offset + p.at * r.scale, size = p.size * r.scale, b = a + size
            let frame = SIMD4(lowHalf: a, highHalf: b), hull = clusters[p.cluster]?.hull ?? frame
            all[i] = Laid(frame: frame, radius: min(p.radius * r.scale, size.min() / 2), reach: p.reach * r.scale)
            clusters[p.cluster, default: ([], hull)].members.append(i)
            clusters[p.cluster]?.hull = SIMD4(lowHalf: pointwiseMin(hull.lowHalf, a), highHalf: pointwiseMax(hull.highHalf, b))
        }
        var words = [SIMD4<Float>](repeating: .zero, count: panes.count * 5)
        for c in clusters.values {
            for a in c.members {
                guard let p = all[a] else { continue }
                var near: [(gap: Float, pane: Int)] = []
                for b in c.members where b != a {
                    guard let q = all[b] else { continue }
                    let gap = max((p.frame.lowHalf - q.frame.highHalf).max(), (q.frame.lowHalf - p.frame.highHalf).max())
                    if gap < p.reach * 2.5 { near.append((gap, b)) }
                }
                if near.count > 8 { near.sort { $0.gap < $1.gap } }
                var who = SIMD8<Float>(repeating: -1), count = 0
                for n in near.prefix(8) { who[count] = Float(n.pane); count += 1 }
                words[a * 5] = p.frame; words[a * 5 + 1] = SIMD4(p.radius, p.reach, panes[a].material, Float(count)); words[a * 5 + 2] = c.hull
                words[a * 5 + 3] = who.lowHalf; words[a * 5 + 4] = who.highHalf
            }
        }
        return words
    }

    // MARK: - Glass that floats

    /// Decides which floating glass needs a picture of what is behind it, and what is in these pictures.
    ///
    /// Only where something ends behind it, be it a letter or another glass, is there something to frost. Glass shares a picture with the
    /// one before if nothing behind it has come since.
    private func frost(_ m: inout Moment) {
        for f in floats where f.start <= instances.count {
            // What is close by shows in it too, so that nothing jumps when it comes nearer.
            let r = m.records[f.space], margin = 24 * scale, a = r.offset + f.at * r.scale - margin, b = a + f.size * r.scale + margin * 2
            let area = SIMD4(lowHalf: a, highHalf: b), behind = whatEnds(in: area, 1..<max(f.start, 1), m.records)
            if behind == .nothing { continue }
            let isMore = whatEnds(in: area, max(m.frosts.last ?? f.start, 1)..<max(f.start, 1), m.records) != .nothing
            if m.frosts.isEmpty || (isMore && m.frosts.count < 3) { m.frosts.append(f.start) }
            // More than three don't happen by design. Then texts vanish behind it, and everything else is seen as it is.
            else if isMore, behind != .writing { continue }
            m.records[f.space].frost = Float(m.frosts.count)
        }
    }

    private enum Ending { case nothing, edge, writing }
    /// Whether an instance ends in an area of the screen, and whether that is a text or a picture.
    private func whatEnds(in area: SIMD4<Float>, _ range: Range<Int>, _ records: [SpaceRecord]) -> Ending {
        var found = Ending.nothing
        for r in instances[range] {
            let i = Instance(record: r), s = records[i.space], offset = SIMD4(s.offset.x, s.offset.y, s.offset.x, s.offset.y)
            let q = SIMD4<Float>(i.frame) * s.scale / 4 + offset
            if s.opacity <= 0 || any(q.lowHalf .>= area.highHalf) || any(q.highHalf .<= area.lowHalf) { continue }
            switch i.kind {
            case .mask, .distance, .picture, .symbol: return .writing
            // What is behind all of it is no busier than the canvas.
            default: if any(q.lowHalf .> area.lowHalf) || any(q.highHalf .< area.highHalf) { found = .edge }
            }
        }
        return found
    }
}

/// How something is seen, apart from where it belongs. Lengths are in points, and angles in turns.
struct Pose: Equatable, BitwiseCopyable, Sendable {
    var x: Float = 0, y: Float = 0, scale: Float = 1, turn: Float = 0, opacity: Float = 1
    /// How much it is still in the box it comes out of, from 0 to 1.
    var zoom: Float = 0
}

/// A turn, as its cosine and sine.
struct Rotation: Sendable {
    var cosine: Float = 1, sine: Float = 0
    init(_ angle: Float) { if angle != 0 { let (s, c) = Maths.sineAndCosine(Double(angle)); cosine = Float(c); sine = Float(s) } }
    @inline(__always) func turned(_ p: SIMD2<Float>) -> SIMD2<Float> { SIMD2(p.x * cosine - p.y * sine, p.x * sine + p.y * cosine) }
}

/// Where the instances of a space are on the screen.
public struct SpaceRecord: Equatable, BitwiseCopyable, Sendable {
    /// Added after scaling, in pixels.
    public var offset = SIMD2<Float>(0, 0)
    public var scale: Float = 1, opacity: Float = 1
    /// Left, top, right and bottom in pixels of the screen. Nothing is painted outside.
    public var clip = SIMD4<Float>(-1e6, -1e6, 1e6, 1e6)
    /// The radius of the clip's corners.
    public var radius: Float = 0
    /// Which picture floating glass in it looks through, from 1. 0 looks at what is really behind.
    public var frost: Float = 0
    /// How far it is turned, clockwise.
    public var angle: Float = 0
    var rotation: Rotation { Rotation(angle) }

    init() {}
    /// Each space has two records: one for what is in it, and after that one for its scroll bar.
    static func number(ofSlot slot: Int) -> Int { slot &* 2 &+ 1 }

    /// 48 bytes, as the shader reads them.
    public typealias Words = InlineArray<3, SIMD4<Float>>
    public var words: Words {
        let r = rotation
        return [SIMD4(offset.x, offset.y, scale, opacity), clip, SIMD4(radius, frost, r.cosine, r.sine)]
    }
}
