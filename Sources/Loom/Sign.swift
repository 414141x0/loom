// Loom/Sign.swift
// A symbol on the screen: how much of it is drawn, and what it does.

import LoomFoundation
public import VectorSymbols
import SIMDKit

/// What a symbol does while it is there.
public enum SymbolEffect: Hashable, Sendable {
    case none
    /// Gets fainter and stronger: something goes on.
    case pulse
    /// Gets a little larger and smaller: something is alive.
    case breathe
    /// Goes round and round.
    case spin
    /// One layer after another lights up.
    case ripple
}

/// A symbol as it is drawn, as a function of time. One that has replaced another still knows that one.
struct Sign: Equatable, Sendable {
    struct Drawn: Equatable, Sendable {
        var symbol: Symbol
        /// Where its lines begin in the table.
        var lines: Int
    }
    var now: Drawn, old: Drawn?
    /// How thick strokes are, in units of the symbol's square.
    var weight: Float = 1.75, isMirrored = false
    var effect = SymbolEffect.none
    /// How many of its layers are lit, from 0 to 1, for what has a strength.
    var level: Float = 1
    /// How much is still missing of it, how far the change from the old one is, and how much it is larger or turned.
    var draw = Motion.none, swap = Motion.none, grow = Motion.none, turn = Motion.none
    /// When the effect began.
    var start = 0.0

    func isMoving(_ t: Double) -> Bool {
        effect != .none || !draw.isDone(t, within: 0.002) || !swap.isDone(t, within: 0.002) || !grow.isDone(t, within: 0.002) || !turn.isDone(t, within: 0.0005)
    }

    /// Two words for all of it, and three for each layer: four of its own, and four of the old one.
    static let words = 2 + 8 * 3, nothing = [SIMD4<Float>](repeating: .zero, count: words)

    func write(at time: Double, to all: inout [SIMD4<Float>]) {
        let change = old == nil ? 0 : min(max(swap.at(time).value, 0), 1), missing = min(max(draw.at(time).value, 0), 1)
        let wave = Float(Maths.sineAndCosine((time - start) * 2 * .pi / 1.8).cosine)
        var scale = 1 + grow.at(time).value, angle = turn.at(time).value, opacity: Float = 1
        switch effect {
        case .none, .ripple: break
        case .pulse: opacity = 0.7 + 0.3 * wave
        case .breathe: scale *= 1 + 0.06 * (1 - wave) / 2
        case .spin: angle += Float(((time - start) / 0.9).truncatingRemainder(dividingBy: 1))
        }
        let spin = Rotation(angle * 2 * .pi), first = all.count
        // While one goes and the other comes, both are out of focus.
        all.append(SIMD4(weight, 0, change * (1 - change) * 9, isMirrored && now.symbol.isDirectional ? -1 : 1))
        all.append(SIMD4(max(scale, 0.01), spin.cosine, spin.sine, opacity))
        var count = 0
        func add(_ d: Drawn, size: Float, _ opacity: Float, missing: Float) {
            var line = d.lines
            let n = Float(d.symbol.layers.count)
            for (i, l) in d.symbol.layers.enumerated() {
                // One layer is drawn after the other, and each begins a little before the last one is done.
                let begin = Float(i) / n * 0.75, share = min(max((1 - missing - begin) / (1 - begin), 0), 1)
                var o = opacity * (l.isSecondary ? 0.5 : 1)
                if level < 1, l.kind != .cut { o *= Float(i) + 0.5 < level * n ? 1 : 0.3 }
                if effect == .ripple {
                    let t = Float(((time - start) / 1.4).truncatingRemainder(dividingBy: 1)) * (n + 1) - Float(i)
                    o *= 0.3 + 0.7 * min(max(t * 3, 0), 1) * min(max((n + 1 - Float(i) - t) * 3, 0), 1)
                }
                // Areas can't be drawn little by little. They come.
                let isLine = l.kind != .fill
                all.append(SIMD4(Float(line), Float(l.segments.count), Float(l.kind.rawValue), isLine ? (share > 0 ? o : 0) : o * share))
                all.append(SIMD4(0, isLine ? share : 1, size, 0))
                all.append(SIMD4(l.middle.x, l.middle.y, 0, 0))
                line += l.segments.count * 2; count += 1
            }
        }
        if let old, change > 0 { add(old, size: 0.6 + 0.4 * change, change, missing: 0) }
        add(now, size: change > 0 ? 1 - 0.4 * change : 1, 1 - change, missing: missing)
        all[first].y = Float(count)
        while all.count < first + Self.words { all.append(.zero) }
    }

    /// The segments of a symbol as the shader reads them: two words each.
    static func lines(of s: Symbol) -> [SIMD4<Float>] {
        var all: [SIMD4<Float>] = []
        for l in s.layers {
            var done: Float = 0
            for g in l.segments {
                let end = done + g.length / max(l.length, 1e-6)
                switch g {
                case .line(let a, let b): all += [SIMD4(lowHalf: a, highHalf: b), SIMD4(0, done, end, 0)]
                case .arc(let m, let r, let start, let sweep): all += [SIMD4(m.x, m.y, start, sweep), SIMD4(r, done, end, 0)]
                }
                done = end
            }
        }
        return all
    }
}

extension DisplayList {
    /// Symbols that look the same share a sign, as long as they do nothing.
    struct Signs {
        struct Key: Hashable { var symbol: Symbol, weight: Float, level: Float, isMirrored: Bool }
        var shared: [Key: Int] = [:]
        /// Those that some elements have for themselves, and places that are free.
        var own: [Int32: Int] = [:], free: [Int] = []
        var lines: [Symbol: Int] = [:]
    }

    private mutating func drawn(_ s: Symbol) -> Sign.Drawn {
        if let at = signs.lines[s] { return Sign.Drawn(symbol: s, lines: at) }
        let at = composition.lines.count
        composition.lines += Sign.lines(of: s)
        signs.lines[s] = at
        return Sign.Drawn(symbol: s, lines: at)
    }
    private mutating func put(_ s: Sign, at place: Int? = nil) -> Int {
        if let i = place ?? signs.free.popLast() { composition.signs[i] = s; return i }
        composition.signs.append(s)
        return composition.signs.count - 1
    }

    /// The number of a symbol for an element. Whoever does something, or did, has a sign of its own.
    mutating func sign(_ m: SymbolLook, for n: Int32, mirrored: Bool, isNew: Bool) -> Int {
        let time = view.time, isMirrored = mirrored && m.symbol.isDirectional, place = signs.own[n], old = signKeys[n]
        let key = Signs.Key(symbol: m.symbol, weight: m.thickness, level: m.level, isMirrored: isMirrored)
        defer { signKeys[n] = SignState(key: key, cue: m.cue) }
        var s = place.flatMap { composition.signs[$0] } ?? Sign(now: drawn(m.symbol), old: nil)
        let isOther = old.map { $0.key.symbol != m.symbol } ?? false, isCued = old.map { $0.cue != m.cue } ?? false
        if place == nil, m.effect == .none, !isOther, !isCued, !(m.draws && isNew) {
            if let i = signs.shared[key] { return i }
            s.weight = m.thickness; s.level = m.level; s.isMirrored = isMirrored
            let i = put(s)
            signs.shared[key] = i
            return i
        }
        s.weight = m.thickness; s.level = m.level; s.isMirrored = isMirrored
        if isOther, let old {
            s.now = drawn(m.symbol)
            // A stroke that is drawn needs nobody to go out of its way.
            if m.draws { s.old = nil; s.draw = Motion(.easeInOut(duration: isCalm ? 0.01 : 0.35), from: 1, at: time) }
            else { s.old = drawn(old.key.symbol); s.swap = Motion(.easeInOut(duration: 0.22), from: 1, at: time) }
        } else if isNew, m.draws { s.draw = Motion(.easeInOut(duration: isCalm ? 0.01 : 0.45).delay(m.delay), from: 1, at: time) }
        if isCued, !isCalm {
            switch m.reaction {
            case .bounce: s.grow = s.grow.kicked(.spring(duration: 0.45, bounce: 0.45), speed: 3.2, at: time)
            case .wiggle: s.turn = s.turn.kicked(.spring(duration: 0.28, bounce: 0.82), speed: 1.1, at: time)
            case .redraw: s.draw = Motion(.easeInOut(duration: 0.45), from: 1, at: time)
            }
        }
        if s.effect != m.effect { s.effect = isCalm && m.effect != .none ? .pulse : m.effect; s.start = time }
        let i = put(s, at: place)
        signs.own[n] = i
        return i
    }
    mutating func forgetSign(_ n: Int32) {
        signKeys[n] = nil
        if let i = signs.own.removeValue(forKey: n) { composition.signs[i] = nil; signs.free.append(i) }
    }
    struct SignState { var key: Signs.Key, cue: UInt64 }
}
