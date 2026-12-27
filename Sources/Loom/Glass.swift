// Loom/Glass.swift
// What the shader has to know about the light and about glass.

import ColorKit
import LoomFoundation
import LoomLayout
import LoomLight

/// Keeps the tables for glass: the light, the kinds of glass there are, and the pieces that run together.
struct Glazier: ~Copyable {
    /// The light everything is seen in.
    var lighting = Lighting.light {
        didSet {
            if lighting != oldValue { isStale = true }
            if lighting.isDark != oldValue.isDark { inks = [:]; last = nil }
        }
    }
    /// Glass that may run together with other glass. The shader knows each piece by its slot.
    var panes = Attached<Void>()
    /// Whether something in the tables is other than when this was cleared.
    var isStale = true

    private struct Kind: Hashable { var glass: Glass, isLight: Bool, isDark: Bool }
    private var numbers: [Kind: UInt16] = [:]
    private(set) var materials: [SIMD4<Float>] = []
    /// Which ink kinds of glass have in this light, and the kind that was asked for last. Every button asks, and finding it out takes a microsecond.
    private var inks: [Glass: Bool] = [:], last: (glass: Glass, isLight: Bool)?

    init() {}

    /// Whether what is written on a kind of glass is written in light ink. In the dark it is, unless the glass has a bright colour.
    mutating func hasLightInk(_ g: Glass) -> Bool {
        if lighting.isDark && g.lamp == 0 { return true }
        if let last, last.glass == g { return last.isLight }
        let v = inks[g] ?? g.hasLightInk(inTheDark: lighting.isDark)
        inks[g] = v; last = (g, v)
        return v
    }

    /// The number of a kind of glass.
    mutating func material(_ g: Glass) -> UInt16 {
        let isLight = hasLightInk(g), k = Kind(glass: g, isLight: isLight, isDark: lighting.isDark)
        if let n = numbers[k] { return n }
        let n = UInt16(truncatingIfNeeded: numbers.count), p = g.pigment
        numbers[k] = n
        // By day, frost is what light falls on. In the dark, a white sheet would be the brightest thing there is.
        let scattering = isLight && g.color == .white ? p.scattering * 0.2 : p.scattering
        materials += [p.absorption.bands.lowHalf, p.absorption.bands.highHalf, SIMD4(scattering, isLight ? 1 : 0, lighting.isDark ? g.lamp : 0, 0)]
        isStale = true
        return n
    }
    /// Colours that change all the time would fill the table. Those that are still used come back.
    var isFull: Bool { numbers.count > 20_000 || meshes.count > 8_000 }
    mutating func forgetKinds() { numbers = [:]; materials = []; inks = [:]; starts = [:]; meshes = [] }

    /// Gradients of many colours, one after the other, and where each begins.
    private(set) var meshes: [SIMD4<Float>] = []
    private var starts: [ColorMesh: Int] = [:]
    mutating func mesh(_ m: ColorMesh) -> Int {
        if let i = starts[m] { return i }
        let i = meshes.count
        starts[m] = i; isStale = true
        meshes.append(SIMD4(Float(m.columns), Float(m.rows), m.lamp.x, m.lamp.y)); meshes.append(SIMD4(m.lampColor, 0))
        meshes += m.colors.map { SIMD4($0, 0) }
        return i
    }

    /// The light as the shader reads it.
    var words: [SIMD4<Float>] {
        let l = lighting
        return [
            SIMD4(l.direction.x, l.direction.y, l.isDark ? 0 : 1, 0), SIMD4(l.glow, 0),
            SIMD4(Lighting.leastInLight, Lighting.mostInDark, 0, 0), l.ambient.bands.lowHalf, l.ambient.bands.highHalf, SIMD4(l.canvas, 0),
        ]
    }
}

extension DisplayList {
    /// Tells the composition which glass there is, after everything has its place.
    mutating func layGlass(_ tree: inout Tree) {
        if glazier.isFull { glazier.forgetKinds(); tree.repaintAll() }
        if !glazier.panes.isEmpty || !composition.panes.isEmpty {
            composition.panes = glazier.panes.allSlots.map { slot in
                let n = glazier.panes.element(at: slot)
                guard n >= 0, tree.isShown(n), let g = tree.nodes[n].look.glass else { return Composition.Pane() }
                let p = position(of: n, tree), around = tree.cluster(of: n)
                return Composition.Pane(
                    space: Int32(p.space), at: SIMD2<Float>(p.at), size: SIMD2<Float>(traces[n].size), radius: radius(of: n, tree) * view.scale,
                    material: Float(glazier.material(g)), reach: tree.nodes[around].look.reach * view.scale, cluster: around)
            }
        }
        composition.floats = []
        for n in tree.floats where tree.isShown(n) && traces[n].total > 0 {
            let slot = Int(tree.spaces.slot(of: n)), p = position(of: n, tree)
            guard slot >= 0 else { continue }
            composition.floats.append(Composition.Floating(
                start: firstInstance(of: n, tree), space: p.space, at: SIMD2<Float>(p.at), size: SIMD2<Float>(traces[n].size)))
        }
        composition.floats.sort { $0.start < $1.start }
        if glazier.isStale { composition.light = glazier.words; composition.materials = glazier.materials; composition.meshes = glazier.meshes }
    }
}
