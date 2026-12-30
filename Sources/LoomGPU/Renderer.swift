// LoomGPU/Renderer.swift
// Sends to the GPU what is new, and draws everything with one call.

import Film
public import GPU
public import Loom

/// Draws an interface.
///
///     try renderer.take(&delivery)                                          // when there is something new
///     let frame = try renderer.draw(at: now, width: 1600, height: 1200)     // anywhere, as often as there is a frame
///
/// Once it has taken an interface, it needs nobody to go on: everything that moves is a function of time, and it can paint any moment.
///
/// The GPU keeps a copy of the instances for each frame it may be behind. Each is brought up to date with what has changed since it was used last.
public struct Renderer<Device: GPUDevice>: ~Copyable {
    private struct Copy { var instances: GPUArray<Instance.Record>?, stale: Range<Int>? }

    private let device: Device, pipeline: GPUPipeline, small: GPUPipeline, blur: GPUPipeline, wipe: GPUPipeline, format: GPUPixelFormat
    /// The picture before everything has changed at once, and when and how large the last one was.
    private var past: GPUTexture?, last: (time: Double, width: Int, height: Int)?
    /// Pictures of what is behind floating glass: as they are painted, blurred along one way, and blurred along both.
    private var frosts: [(painted: GPUTexture, half: GPUTexture, whole: GPUTexture)] = [], frostSize = SIMD2(0, 0)
    private var copies: [Copy]
    private var composition = Composition()
    private var turn = 0
    private var masks: [GPUTexture?] = [], colors: [GPUTexture?] = []
    /// Films: the picture of each that was sent last, and where. The GPU may still be reading the ones before it.
    private var films: [Film?] = []
    private struct Film {
        let reel: Reel
        var number = 0, turn = 0, size = SIMD8<Int>.zero, sets: [[GPUTexture]] = [], mixes = [SIMD4<Float>](repeating: .zero, count: 4)
        var planes: [GPUTexture] { sets.isEmpty ? [] : sets[turn] }
    }
    private let isBound: Bool
    /// How many bytes the last frame has sent.
    public private(set) var sent = 0

    /// - Parameter framesInFlight: How many frames the GPU may be behind.
    public init(_ device: Device, target: GPUPixelFormat = .bgra8, framesInFlight: Int = 3) throws(GPUError) {
        precondition(framesInFlight > 0)
        // A device that can't tell where a texture is says 0.
        let probe = try device.makeTexture(width: 1, height: 1, format: .r8)
        let isBound = probe.address == 0
        device.release(probe)
        // Shaders lay one over the other themselves: they read what is there. Where they can't, blending is left to the GPU.
        let source = Shader.metal(isBound: isBound)
        func make(_ vertex: String, _ fragment: String, _ target: GPUPixelFormat, blends: Bool) throws(GPUError) -> GPUPipeline {
            try device.makePipeline(GPUPipelineDescriptor(source: source, vertex: vertex, fragment: fragment, target: target, blends: blends))
        }
        let whole = try make("loom_vertex", "loom_fragment", target, blends: isBound)
        let quarter = try make("loom_vertex", "loom_fragment", .rgba16Float, blends: isBound)
        let soft = try make("loom_whole", "loom_blur", .rgba16Float, blends: false)
        let hole = try make("loom_whole", "loom_wipe", target, blends: true)
        self.device = device; self.isBound = isBound
        pipeline = whole; small = quarter; blur = soft; wipe = hole; format = target
        // One more, for the frame in which the last picture is painted once again.
        copies = [Copy](repeating: Copy(instances: nil, stale: nil), count: framesInFlight + 1)
    }

    /// What there is to do for a frame. Give it to the device with what you submit next.
    public struct Frame: Sendable {
        /// Small pictures that have to be there first. Most of the time, there are none.
        public var before: [GPUPass] = []
        /// Everything else, in one pass that need not be cleared: the first instance covers it.
        public var draws: [GPUDraw] = []
        /// Whether the next one will be another one, even if nobody changes anything.
        public var isMoving = false
        public init() {}
    }

    /// Whether there would be something else to see at another time.
    public func isMoving(at time: Double) -> Bool { composition.isMoving(at: time) }

    /// Whether a film has another picture for this time than the one that was painted.
    public func hasNewPicture(at time: Double) -> Bool {
        composition.films.indices.contains { i in
            guard let r = composition.films[i] else { return false }
            return r.picture(at: time)?.number ?? 0 != (i < films.count && films[i]?.reel === r ? films[i]!.number : 0)
        }
    }
    /// Whether a film is on its way, so that there will be other pictures soon.
    public var isPlaying: Bool { composition.films.contains { $0.map { $0.rate != 0 || $0.isWaiting } ?? false } }

    /// Sends the pictures of all films for a time.
    private mutating func sendFilms(at time: Double) throws(GPUError) {
        while films.count < composition.films.count { films.append(nil) }
        for i in films.indices {
            let reel = i < composition.films.count ? composition.films[i] : nil
            if let f = films[i], f.reel !== reel { for s in f.sets { for t in s { device.release(t) } }; films[i] = nil }
            guard let reel, let (p, n) = reel.picture(at: time) else { continue }
            var f = films[i] ?? Film(reel: reel)
            if f.number == n { continue }
            let size = SIMD8(p.width, p.height, p.colorWidth, p.colorHeight, p.bytesPerNumber, 0, 0, 0)
            if f.size != size {
                for s in f.sets { for t in s { device.release(t) } }
                f.sets = []; f.size = size
                for _ in 0..<copies.count {
                    var s: [GPUTexture] = []
                    for k in 0..<3 { s.append(try device.makeTexture(width: k > 0 ? p.colorWidth : p.width, height: k > 0 ? p.colorHeight : p.height, format: p.bytesPerNumber == 1 ? .r8 : .r16)) }
                    f.sets.append(s)
                }
            }
            f.turn = (f.turn + 1) % f.sets.count; f.number = n
            let planes = f.planes
            try p.forEachPart { plane, rows, numbers, step throws(GPUError) in
                try device.write(numbers, bytesPerRow: step, to: planes[plane], x: 0, y: rows.lowerBound, width: plane > 0 ? p.colorWidth : p.width, height: rows.count)
            }
            sent &+= (p.width * p.height + 2 * p.colorWidth * p.colorHeight) * p.bytesPerNumber
            let m = p.mix, most: Float = p.bytesPerNumber == 1 ? 255 : 65535, scale = SIMD4(most, most, most, 1)
            let light: Float = switch p.colors.transfer { case 16: 2; case 18: 3; default: 0 }, gamut: Float = switch p.colors.primaries { case 9: 2; case 11, 12: 1; default: 0 }
            f.mixes = [m.red * scale, m.green * scale, m.blue * scale, SIMD4(light == 0 && gamut > 0 ? 1 : light, gamut, 0, 0)]
            films[i] = f
        }
    }

    /// Takes over what is new in an interface.
    public mutating func take(_ delivery: inout Delivery) throws(GPUError) {
        if delivery.wipes(composition) { try keep() }
        for p in delivery.takePatches() { try send(p, pageSize: delivery.pageSize) }
        guard let c = delivery.take(into: &composition) else { return }
        for i in copies.indices { copies[i].stale = copies[i].stale.map { min($0.lowerBound, c.lowerBound)..<max($0.upperBound, c.upperBound) } ?? c }
    }

    /// Paints what was seen last into a picture, before it is something else.
    private mutating func keep() throws(GPUError) {
        guard let last, last.width > 0, last.height > 0 else { return }
        let f = try draw(at: last.time, width: last.width, height: last.height)
        if f.draws.isEmpty { return }
        let t = try device.makeTexture(width: last.width, height: last.height, format: format)
        if let past { device.release(past) }
        past = t
        // It has to be there before the pictures of letters and lines in it are others. That takes some milliseconds, once.
        try device.wait(for: device.submit(f.before + [GPUPass(target: t, clearColor: .zero, draws: f.draws)]))
    }

    /// What to draw at a time on something `width` by `height` pixels large.
    public mutating func draw(at time: Double, width: Int, height: Int) throws(GPUError) -> Frame {
        sent = 0
        last = (time, width, height)
        try sendFilms(at: time)
        let stride = MemoryLayout<Instance.Record>.stride, count = composition.instances.count
        if count == 0 { return Frame() }
        turn = (turn &+ 1) % copies.count
        var copy = copies[turn]
        if (copy.instances?.count ?? 0) < count {
            if let old = copy.instances { device.release(old) }
            copy.instances = try device.makeArray(of: Instance.Record.self, count: max(1024, count &* 3 / 2))
            copy.stale = 0..<count
        }
        guard let instances = copy.instances else { throw .outOfMemory }
        if let s = copy.stale?.clamped(to: 0..<count), !s.isEmpty {
            try device.write(composition.instances.span.extracting(s), to: instances[s])
            sent &+= s.count &* stride
        }
        copy.stale = nil
        copies[turn] = copy

        let moment = composition.moment(at: time), records = moment.spaceWords
        let table = try device.temporary(records.span)
        sent &+= records.count &* MemoryLayout<SpaceRecord.Words>.stride

        let light = composition.table(moment), lit = try device.temporary(light.all.span)
        sent &+= light.all.count &* MemoryLayout<SIMD4<Float>>.stride

        // What is behind floating glass, a quarter as wide and high. That is a sixteenth of the pixels, and nobody sees it sharp.
        var frame = Frame()
        frame.isMoving = moment.isMoving
        let ends = moment.frosts, grain = 4
        if !ends.isEmpty { try makeFrosts(ends.count, SIMD2((width &+ grain &- 1) / grain, (height &+ grain &- 1) / grain)) }
        // Films are rare, and take more room than everything else.
        var shown = GPUPointer<UInt8>.null
        let planes = films.prefix(Shader.films).flatMap { f in f.map(\.planes) ?? [.none, .none, .none] }
        if !planes.isEmpty {
            var words: [UInt64] = []
            for i in 0..<Shader.films { for m in i < films.count ? films[i]?.mixes ?? [] : [] { words += [m.lowHalf, m.highHalf].map { UInt64($0.y.bitPattern) << 32 | UInt64($0.x.bitPattern) } }; while words.count < (i + 1) * 8 { words.append(0) } }
            for i in 0..<Shader.films * 3 { words.append(i < planes.count ? planes[i].address : 0) }
            shown = try device.temporary(words.span.bytes)
        }
        func arguments(grain: Int, frosts count: Int) -> GPUArguments {
            var a = GPUArguments(instances, table, lit, SIMD2(Float(width), Float(height)), Float(grain))
            for start in light.starts { a.append(start) }
            a.append(shown)
            // Places without a texture are never read.
            for i in 0..<Shader.pages { a.append(i < masks.count ? masks[i] ?? .none : .none) }
            for i in 0..<Shader.colorPages { a.append(i < colors.count ? colors[i] ?? .none : .none) }
            for i in 0..<3 { a.append(i < count ? frosts[i].whole : .none) }
            if isBound { for i in 0..<Shader.boundFilms * 3 { a.append(i < planes.count ? planes[i] : .none) } }
            return a
        }
        for (i, end) in ends.enumerated() {
            let t = frosts[i], pixel = SIMD2<Float>(1, 1) / SIMD2<Float>(frostSize)
            frame.before.append(GPUPass(target: t.painted, clearColor: .zero, draws: [GPUDraw(small, instanceCount: end, arguments(grain: grain, frosts: i))]))
            for (from, to, step) in [(t.painted, t.half, SIMD2(pixel.x, 0)), (t.half, t.whole, SIMD2(0, pixel.y))] {
                let a = GPUArguments(step, 8 * composition.scale / Float(grain), UInt32(step.y == 0 ? 1 : 0), from)
                frame.before.append(GPUPass(target: to, clearColor: .zero, draws: [GPUDraw(blur, instanceCount: 1, a)]))
            }
        }
        frame.draws = [GPUDraw(pipeline, instanceCount: count, arguments(grain: 1, frosts: ends.count))]
        if let t = past {
            if let w = composition.wipe, !w.isDone(at: time) {
                let s = w.state(at: time, width: Float(width), height: Float(height))
                frame.draws.append(GPUDraw(wipe, instanceCount: 1, GPUArguments(SIMD2(Float(width), Float(height)), s.place, s.radius, s.opacity, composition.scale, Float(0), t)))
                frame.isMoving = true
            } else { device.release(t); past = nil }
        }
        return frame
    }

    private mutating func makeFrosts(_ count: Int, _ size: SIMD2<Int>) throws(GPUError) {
        if size != frostSize {
            for f in frosts { device.release(f.painted); device.release(f.half); device.release(f.whole) }
            frosts = []; frostSize = size
        }
        while frosts.count < count {
            func make() throws(GPUError) -> GPUTexture { try device.makeTexture(width: size.x, height: size.y, format: .rgba16Float) }
            frosts.append((try make(), try make(), try make()))
        }
    }

    private mutating func send(_ p: Delivery.Patch, pageSize size: Int) throws(GPUError) {
        while (p.isColor ? colors.count : masks.count) <= p.page { if p.isColor { colors.append(nil) } else { masks.append(nil) } }
        let known = p.isColor ? colors[p.page] : masks[p.page]
        let texture = if let known { known } else { try device.makeTexture(width: size, height: size, format: p.isColor ? .rgba8 : .r8) }
        if p.isColor { colors[p.page] = texture } else { masks[p.page] = texture }
        try device.write(p.pixels.span, bytesPerRow: p.width &* (p.isColor ? 4 : 1), to: texture, x: p.x, y: p.y, width: p.width, height: p.height)
        sent &+= p.pixels.count
    }
}
