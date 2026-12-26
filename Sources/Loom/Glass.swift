// Loom/Glass.swift
// What the shader has to know about the light and about glass.

import LoomLayout
import LoomLight

/// Keeps the tables for glass.
struct Glazier: ~Copyable {
    private struct Kind: Hashable { var glass: Glass, isLight: Bool }
    private var numbers: [Kind: UInt16] = [:]
    private var materials: [SIMD4<Float>] = [], light: [SIMD4<Float>] = [], paneWords: [SIMD4<Float>] = []
    /// Elements that may run together with others.
    var panes = Slots<Int32>()
    fileprivate(set) var frosts: [Int] = []
    /// Whether the light is another one.
    var isStale = true
    private var isNew = true

    init() {}

    /// Which ink kinds of glass have by day, and the kind that was asked for last. Finding it out takes a microsecond, and every button asks.
    private var inks: [Glass: Bool] = [:], last: (glass: Glass, isLight: Bool)?
    mutating func hasLightInk(_ g: Glass, isDay: Bool) -> Bool {
        if !isDay { return true }
        if let last, last.glass == g { return last.isLight }
        let v = inks[g] ?? g.hasLightInk(isDay: true)
        inks[g] = v; last = (g, v)
        return v
    }

    /// The number of a kind of glass with light or dark ink on it.
    mutating func material(_ g: Glass, isLight: Bool) -> UInt16 {
        let k = Kind(glass: g, isLight: isLight)
        if let n = numbers[k] { return n }
        // Colours that change all the time would fill the table. Those that are still used come back.
        let n = UInt16(truncatingIfNeeded: numbers.count), p = g.pigment
        numbers[k] = n
        materials.append(p.absorption.bands.lowHalf); materials.append(p.absorption.bands.highHalf)
        materials.append(SIMD4(p.scattering, isLight ? 1 : 0, 0, 0))
        isNew = true
        return n
    }
    var isFull: Bool { numbers.count > 20_000 }
    mutating func forget() { numbers = [:]; materials = []; inks = [:] }

    fileprivate mutating func setLight(_ d: Daylight) {
        isStale = false; isNew = true
        light = [
            SIMD4(d.direction.x, d.direction.y, d.isDay ? 1 : 0, 0), SIMD4(d.glow, 0), SIMD4(d.spot.x, d.spot.y, Daylight.leastByDay, Daylight.mostByNight),
            d.ambient.bands.lowHalf, d.ambient.bands.highHalf,
        ]
        for c in d.sky { light.append(SIMD4(c, 0)) }
    }
    fileprivate mutating func setPanes(_ w: [SIMD4<Float>]) { if w != paneWords { paneWords = w; isNew = true } }

    var words: (all: [SIMD4<Float>], materials: Int, panes: Int) { (light + materials + paneWords, light.count, light.count + materials.count) }
    /// Whether something is another one since this was asked.
    mutating func takeIsNew() -> Bool { let n = isNew; isNew = false; return n }
}

extension UI {
    /// Brings the tables up to date, after everything has its place.
    mutating func layGlass(isOther: Bool) {
        if glazier.isStale { glazier.setLight(daylight) }
        if !glazier.panes.all.isEmpty { placePanes() }
        if isOther || !floats.isEmpty { placeFrosts() }
        if glazier.isFull { glazier.forget(); repaintAll() }
    }

    // MARK: - Glass that runs together

    /// Works out where glass is that may run together, and what is near it.
    private mutating func placePanes() {
        struct Pane { var frame: SIMD4<Float>, radius: Float, material: Float, reach: Float, cluster: Int32, near: [Int] }
        var all = [Pane?](repeating: nil, count: glazier.panes.all.count), clusters: [Int32: [Int]] = [:], hulls: [Int32: SIMD4<Float>] = [:]
        for k in all.indices {
            guard let n = glazier.panes.all[k], isShown(n), let g = nodes[Int(n)].look.glass else { continue }
            let p = cluster(of: n), s = place(of: n), f = s.corner, e = f + SIMD2<Float>(nodes[Int(n)].paintedSize) * s.scale, box = SIMD4(f.x, f.y, e.x, e.y)
            let l = nodes[Int(n)].look, reach = nodes[Int(p)].look.reach * scale * s.scale
            all[k] = Pane(frame: box, radius: min(l.radius * scale * s.scale, min(e.x - f.x, e.y - f.y) / 2), material: Float(glazier.material(g, isLight: glazier.hasLightInk(g, isDay: daylight.isDay))), reach: reach, cluster: p, near: [])
            clusters[p, default: []].append(k)
            hulls[p] = hulls[p].map { SIMD4(min($0.x, box.x), min($0.y, box.y), max($0.z, box.z), max($0.w, box.w)) } ?? box
        }
        for members in clusters.values {
            for a in members {
                guard let p = all[a] else { continue }
                var near: [(Float, Int)] = []
                for b in members where b != a {
                    guard let q = all[b] else { continue }
                    let gap = max(max(p.frame.x - q.frame.z, q.frame.x - p.frame.z), max(p.frame.y - q.frame.w, q.frame.y - p.frame.w))
                    if gap < p.reach * 2.5 { near.append((gap, b)) }
                }
                if near.count > 8 { near.sort { $0.0 < $1.0 } }
                all[a]?.near = near.prefix(8).map { $0.1 }
            }
        }
        var words: [SIMD4<Float>] = []
        words.reserveCapacity(all.count * 5)
        for p in all {
            guard let p else { for _ in 0..<5 { words.append(.zero) }; continue }
            var near = SIMD8<Float>(repeating: -1)
            for (i, b) in p.near.enumerated() { near[i] = Float(b) }
            words.append(p.frame)
            words.append(SIMD4(p.radius, p.reach, p.material, Float(p.near.count)))
            words.append(hulls[p.cluster] ?? p.frame); words.append(near.lowHalf); words.append(near.highHalf)
        }
        glazier.setPanes(words)
    }

    /// Where an element was painted, in pixels of the screen.
    private func place(of n: Int32) -> (corner: SIMD2<Float>, scale: Float) {
        var at = SIMD2<Int32>(0, 0), i = n
        while i >= 0 {
            let slot = Int(nodes[Int(i)].space)
            if slot >= 0, let s = spaces.all[slot], s.isWhole || i != n {
                let r = records[slot &* 2 &+ 1]
                return (r.offset + SIMD2<Float>(s.isWhole ? at : at &- s.anchor) * r.scale, r.scale)
            }
            at = at &+ nodes[Int(i)].painted
            if nodes[Int(i)].flags.contains(.isOverlay) { break }
            i = boxes[i].parent
        }
        return (SIMD2<Float>(at), 1)
    }

    // MARK: - Glass that floats

    /// Decides which floating glass needs a picture of what is behind it, and what is in these pictures.
    ///
    /// Only where something ends behind it, be it a letter or another glass, is there something to frost. Glass shares a picture with the one before if nothing behind it has come since.
    private mutating func placeFrosts() {
        glazier.frosts.removeAll(keepingCapacity: true)
        for k in records.indices { records[k].frost = 0 }
        if floats.isEmpty { return }
        var all: [(start: Int, node: Int32)] = []
        for n in floats where isShown(n) {
            var start = 1, i = n
            while i >= 0 { start &+= Int(nodes[Int(i)].start); if nodes[Int(i)].flags.contains(.isOverlay) { break }; i = boxes[i].parent }
            all.append((start, n))
        }
        all.sort { $0.start < $1.start }
        for (start, n) in all where nodes[Int(n)].total > 0 {
            let slot = Int(nodes[Int(n)].space), p = place(of: n), e = p.corner + SIMD2<Float>(nodes[Int(n)].paintedSize) * p.scale
            guard slot >= 0, start <= painter.instances.count else { continue }
            // What is close by shows in it too, so that nothing jumps when it comes nearer.
            let around = SIMD4(p.corner.x, p.corner.y, e.x, e.y) + SIMD4(-1, -1, 1, 1) * 24 * scale
            /// Whether something behind it ends there, and whether that is a text or a picture.
            func look(at instances: Range<Int>) -> (isBusy: Bool, isWritten: Bool) {
                var isBusy = false
                for r in painter.instances[instances] {
                    let kind = r[13] & 0xFF, s = records[Int(r[12])], q = SIMD4<Float>(SIMD4<Int16>(truncatingIfNeeded: r.lowHalf.lowHalf)) * s.scale / 4 + SIMD4(s.offset.x, s.offset.y, s.offset.x, s.offset.y)
                    if q.x >= around.z || q.z <= around.x || q.y >= around.w || q.w <= around.y { continue }
                    if kind >= 3 && kind <= 5 { return (true, true) }
                    // What is behind all of it is no more busy than the sky.
                    if !(q.x <= around.x && q.y <= around.y && q.z >= around.z && q.w >= around.w) { isBusy = true }
                }
                return (isBusy, false)
            }
            let behind = look(at: 1..<start)
            if !behind.isBusy { continue }
            let last = glazier.frosts.last ?? start
            if glazier.frosts.isEmpty || (glazier.frosts.count < 3 && look(at: last..<start).isBusy) { glazier.frosts.append(start) }
            // More than three don't happen by design. Then texts vanish behind it rather than being in its way, and everything else is seen as it is.
            else if glazier.frosts.count == 3, !behind.isWritten, look(at: last..<start).isBusy { continue }
            records[slot &* 2 &+ 1].frost = Float(glazier.frosts.count)
        }
    }
}
