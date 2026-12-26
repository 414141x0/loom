// Loom/Glass.swift
// What the shader has to know about the light and about glass.

import LoomFoundation
import LoomLayout
import LoomLight

/// Keeps the tables for glass: the light of the hour, the kinds of glass there are, and the pieces that run together.
struct Glazier: ~Copyable {
    /// The light everything is seen in.
    var daylight = Daylight(sun: Sun(altitude: 38, azimuth: 150)) { didSet { if daylight != oldValue { isStale = true } } }
    /// Whether the light is another one than in the table.
    private(set) var isStale = true
    /// Glass that may run together with other glass. The shader knows each piece by its slot.
    var panes = Attached<Void>()
    /// For each picture of what is behind floating glass, how many instances are in it.
    fileprivate(set) var frosts: [Int] = []

    private struct Kind: Hashable { var glass: Glass, isLight: Bool }
    private var numbers: [Kind: UInt16] = [:]
    private var light: [SIMD4<Float>] = [], materials: [SIMD4<Float>] = [], paneWords: [SIMD4<Float>] = []
    private var isNew = true
    /// Which ink kinds of glass have by day, and the kind that was asked for last. Every button asks, and finding it out takes a microsecond.
    private var inks: [Glass: Bool] = [:], last: (glass: Glass, isLight: Bool)?

    init() {}

    /// Whether what is written on a kind of glass is written in light ink. By night, everything is.
    mutating func hasLightInk(_ g: Glass) -> Bool {
        if !daylight.isDay { return true }
        if let last, last.glass == g { return last.isLight }
        let v = inks[g] ?? g.hasLightInkByDay
        inks[g] = v; last = (g, v)
        return v
    }

    /// The number of a kind of glass.
    mutating func material(_ g: Glass) -> UInt16 {
        let isLight = hasLightInk(g), k = Kind(glass: g, isLight: isLight)
        if let n = numbers[k] { return n }
        let n = UInt16(truncatingIfNeeded: numbers.count), p = g.pigment
        numbers[k] = n
        materials += [p.absorption.bands.lowHalf, p.absorption.bands.highHalf, SIMD4(p.scattering, isLight ? 1 : 0, 0, 0)]
        isNew = true
        return n
    }
    /// Colours that change all the time would fill the table. Those that are still used come back.
    var isFull: Bool { numbers.count > 20_000 }
    mutating func forgetKinds() { numbers = [:]; materials = []; inks = [:] }

    fileprivate mutating func layLight() {
        guard isStale else { return }
        isStale = false; isNew = true
        let d = daylight
        light = [
            SIMD4(d.direction.x, d.direction.y, d.isDay ? 1 : 0, 0), SIMD4(d.glow, 0),
            SIMD4(d.spot.x, d.spot.y, Daylight.leastByDay, Daylight.mostByNight), d.ambient.bands.lowHalf, d.ambient.bands.highHalf,
        ] + d.sky.map { SIMD4($0, 0) }
    }
    fileprivate mutating func setPanes(_ w: [SIMD4<Float>]) { if w != paneWords { paneWords = w; isNew = true } }

    var words: (all: [SIMD4<Float>], materials: Int, panes: Int) {
        (light + materials + paneWords, light.count, light.count + materials.count)
    }
    /// Whether something in the tables is new since this was asked.
    mutating func takeIsNew() -> Bool { defer { isNew = false }; return isNew }
}

extension DisplayList {
    /// Brings the tables up to date, after everything has its place.
    mutating func layGlass(_ tree: inout Tree, isOther: Bool) {
        glazier.layLight()
        if !glazier.panes.isEmpty { placePanes(tree) }
        if isOther || !tree.floats.isEmpty { placeFrosts(tree) }
        if glazier.isFull { glazier.forgetKinds(); tree.repaintAll() }
    }

    // MARK: - Glass that runs together

    private struct Pane { var frame: SIMD4<Float>, radius: Float, material: Float, reach: Float, cluster: Int32, near: [Int] = [] }

    /// Works out where glass is that may run together, and what is near it.
    private mutating func placePanes(_ tree: borrowing Tree) {
        var all = [Pane?](repeating: nil, count: glazier.panes.allSlots.count)
        var clusters: [Int32: (members: [Int], hull: SIMD4<Float>)] = [:]
        for slot in glazier.panes.allSlots {
            let n = glazier.panes.element(at: slot)
            guard n >= 0, tree.isShown(n), let g = tree.nodes[n].look.glass else { continue }
            let p = tree.cluster(of: n), (a, scale) = corner(of: n, tree), size = SIMD2<Float>(traces[n].size) * scale, b = a + size
            let pane = Pane(
                frame: SIMD4(a.x, a.y, b.x, b.y), radius: min(tree.nodes[n].look.radius * view.scale * scale, size.min() / 2),
                material: Float(glazier.material(g)), reach: tree.nodes[p].look.reach * view.scale * scale, cluster: p)
            all[Int(slot)] = pane
            let hull = clusters[p]?.hull ?? pane.frame
            clusters[p, default: ([], hull)].members.append(Int(slot))
            clusters[p]?.hull = SIMD4(lowHalf: pointwiseMin(hull.lowHalf, a), highHalf: pointwiseMax(hull.highHalf, b))
        }
        for c in clusters.values {
            for a in c.members {
                guard let p = all[a] else { continue }
                var near: [(gap: Float, slot: Int)] = []
                for b in c.members where b != a {
                    guard let q = all[b] else { continue }
                    let gap = max((p.frame.lowHalf - q.frame.highHalf).max(), (q.frame.lowHalf - p.frame.highHalf).max())
                    if gap < p.reach * 2.5 { near.append((gap, b)) }
                }
                if near.count > 8 { near.sort { $0.gap < $1.gap } }
                all[a]?.near = near.prefix(8).map { $0.slot }
            }
        }
        var words: [SIMD4<Float>] = []
        words.reserveCapacity(all.count * 5)
        for p in all {
            guard let p else { words += repeatElement(.zero, count: 5); continue }
            var near = SIMD8<Float>(repeating: -1)
            for (i, b) in p.near.enumerated() { near[i] = Float(b) }
            let hull = clusters[p.cluster]?.hull ?? p.frame
            words += [p.frame, SIMD4(p.radius, p.reach, p.material, Float(p.near.count)), hull, near.lowHalf, near.highHalf]
        }
        glazier.setPanes(words)
    }

    // MARK: - Glass that floats

    /// Decides which floating glass needs a picture of what is behind it, and what is in these pictures.
    ///
    /// Only where something ends behind it, be it a letter or another glass, is there something to frost. Glass shares a picture with the
    /// one before if nothing behind it has come since.
    private mutating func placeFrosts(_ tree: borrowing Tree) {
        glazier.frosts.removeAll(keepingCapacity: true)
        for k in records.indices { records[k].frost = 0 }
        var all: [(start: Int, node: Int32)] = []
        for n in tree.floats where tree.isShown(n) && traces[n].total > 0 { all.append((firstInstance(of: n, tree), n)) }
        all.sort { $0.start < $1.start }
        for (start, n) in all {
            let slot = Int(tree.spaces.slot(of: n))
            guard slot >= 0, start <= instances.count else { continue }
            // What is close by shows in it too, so that nothing jumps when it comes nearer.
            let p = corner(of: n, tree), margin = 24 * view.scale, a = p.at - margin, b = p.at + SIMD2<Float>(traces[n].size) * p.scale + margin
            let area = SIMD4(a.x, a.y, b.x, b.y), behind = whatEnds(in: area, 1..<start)
            if behind == .nothing { continue }
            let isMore = whatEnds(in: area, (glazier.frosts.last ?? start)..<start) != .nothing
            if glazier.frosts.isEmpty || (isMore && glazier.frosts.count < 3) { glazier.frosts.append(start) }
            // More than three don't happen by design. Then texts vanish behind it, and everything else is seen as it is.
            else if isMore, behind != .writing { continue }
            records[SpaceRecord.number(ofSlot: slot)].frost = Float(glazier.frosts.count)
        }
    }

    private enum Ending { case nothing, edge, writing }
    /// Whether an instance ends in an area of the screen, and whether that is a text or a picture.
    private func whatEnds(in area: SIMD4<Float>, _ range: Range<Int>) -> Ending {
        var found = Ending.nothing
        for r in instances[range] {
            let i = Instance(record: r), s = records[i.space], offset = SIMD4(s.offset.x, s.offset.y, s.offset.x, s.offset.y)
            let q = SIMD4<Float>(i.frame) * s.scale / 4 + offset
            if any(q.lowHalf .>= area.highHalf) || any(q.highHalf .<= area.lowHalf) { continue }
            switch i.kind {
            case .mask, .distance, .picture: return .writing
            // What is behind all of it is no more busy than the sky.
            default: if any(q.lowHalf .> area.lowHalf) || any(q.highHalf .< area.highHalf) { found = .edge }
            }
        }
        return found
    }
}
