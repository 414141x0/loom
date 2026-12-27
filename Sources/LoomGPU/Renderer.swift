// LoomGPU/Renderer.swift
// Sends to the GPU what is new, and draws everything with one call.

import Film
public import GPU
public import Loom

/// Draws an interface.
///
///     try renderer.take(&delivery, with: &gpu)                                          // when there is something new
///     let frame = try renderer.draw(at: now, width: 1600, height: 1200, with: &gpu)     // anywhere, as often as there is a frame
///
/// Once it has taken an interface, it needs nobody to go on: everything that moves is a function of time, and it can paint any moment.
///
/// The GPU keeps a copy of the instances for each frame it may be behind. Each is brought up to date with what has changed since it was used last.
public struct Renderer<Device: GPUDevice>: ~Copyable {
    private struct Copy { var buffer: GPUBuffer?, stale: Range<Int>? }

    private let pipeline: GPUPipeline, small: GPUPipeline, blur: GPUPipeline, wipe: GPUPipeline, format: GPUPixelFormat
    /// The picture before everything has changed at once, and when and how large the last one was.
    private var past: GPUTexture?, last: (time: Double, width: Int, height: Int)?
    /// Pictures of what is behind floating glass: as they are painted, blurred along one way, and blurred along both.
    private var frosts: [(painted: GPUTexture, half: GPUTexture, whole: GPUTexture)] = [], frostSize = SIMD2(0, 0)
    private var lights: GPUFrameBuffer
    private var copies: [Copy]
    private var composition = Composition()
    private var turn = 0
    private var spaces: GPUFrameBuffer
    private var masks: [GPUTexture?] = [], colors: [GPUTexture?] = []
    /// Films: the picture of each that was sent last, and where. The GPU may still be reading the ones before it.
    private var films: [Film?] = []
    private struct Film {
        let reel: Reel
        var number = 0, turn = 0, size = SIMD3(0, 0, 0), sets: [[GPUTexture]] = [], mixes = [SIMD4<Float>](repeating: .zero, count: 4)
        var planes: [GPUTexture] { sets.isEmpty ? [] : sets[turn] }
    }
    private let isBound: Bool
    /// Buffers that became too small, and how many frames may still be reading them.
    private var retired: [(buffer: GPUBuffer, frames: Int)] = []
    /// The same for pictures of another size.
    private var old: [(texture: GPUTexture, frames: Int)] = []
    /// How many bytes the last frame has sent.
    public private(set) var sent = 0

    /// - Parameter framesInFlight: How many frames the GPU may be behind.
    public init(_ device: inout Device, target: GPUPixelFormat = .bgra8, framesInFlight: Int = 3) throws(GPUError) {
        precondition(framesInFlight > 0)
        // A device that can't tell where a texture is says 0.
        let probe = try device.makeTexture(width: 1, height: 1, format: .r8)
        let isBound = try device.address(of: probe).rawValue == 0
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
        self.isBound = isBound
        pipeline = whole; small = quarter; blur = soft; wipe = hole; format = target
        // One more, for the frame in which the last picture is painted once again.
        lights = GPUFrameBuffer(framesInFlight: framesInFlight + 1)
        copies = [Copy](repeating: Copy(buffer: nil, stale: nil), count: framesInFlight + 1)
        spaces = GPUFrameBuffer(framesInFlight: framesInFlight + 1)
    }

    /// What there is to do for a frame.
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
    private mutating func sendFilms(at time: Double, with device: inout Device) throws(GPUError) {
        while films.count < composition.films.count { films.append(nil) }
        for i in films.indices {
            let reel = i < composition.films.count ? composition.films[i] : nil
            if let f = films[i], f.reel !== reel { for s in f.sets { for t in s { old.append((t, copies.count)) } }; films[i] = nil }
            guard let reel, let (p, n) = reel.picture(at: time) else { continue }
            var f = films[i] ?? Film(reel: reel)
            if f.number == n { continue }
            let size = SIMD3(p.width, p.height, p.bytesPerNumber)
            if f.size != size {
                for s in f.sets { for t in s { old.append((t, copies.count)) } }
                f.sets = []; f.size = size
                for _ in 0..<copies.count {
                    var s: [GPUTexture] = []
                    for k in 0..<3 { s.append(try device.makeTexture(width: k > 0 ? (p.width + 1) / 2 : p.width, height: k > 0 ? (p.height + 1) / 2 : p.height, format: p.bytesPerNumber == 1 ? .r8 : .r16)) }
                    f.sets.append(s)
                }
            }
            f.turn = (f.turn + 1) % f.sets.count; f.number = n
            let planes = f.planes
            try p.forEachPart { plane, rows, numbers, step throws(GPUError) in
                try device.write(numbers, bytesPerRow: step, to: planes[plane], x: 0, y: rows.lowerBound, width: plane > 0 ? (p.width + 1) / 2 : p.width, height: rows.count)
            }
            sent &+= p.width * p.height * p.bytesPerNumber * 3 / 2
            let m = p.mix, most: Float = p.bytesPerNumber == 1 ? 255 : 65535, scale = SIMD4(most, most, most, 1)
            let light: Float = switch p.colors.transfer { case 16: 2; case 18: 3; default: 0 }, gamut: Float = switch p.colors.primaries { case 9: 2; case 11, 12: 1; default: 0 }
            f.mixes = [m.red * scale, m.green * scale, m.blue * scale, SIMD4(light == 0 && gamut > 0 ? 1 : light, gamut, 0, 0)]
            films[i] = f
        }
    }

    /// Takes over what is new in an interface.
    public mutating func take(_ delivery: inout Delivery, with device: inout Device) throws(GPUError) {
        if delivery.wipes(composition) { try keep(with: &device) }
        for p in delivery.takePatches() { try send(p, pageSize: delivery.pageSize, with: &device) }
        guard let c = delivery.take(into: &composition) else { return }
        for i in copies.indices { copies[i].stale = copies[i].stale.map { min($0.lowerBound, c.lowerBound)..<max($0.upperBound, c.upperBound) } ?? c }
    }

    /// Paints what was seen last into a picture, before it is something else.
    private mutating func keep(with device: inout Device) throws(GPUError) {
        guard let last, last.width > 0, last.height > 0 else { return }
        let f = try draw(at: last.time, width: last.width, height: last.height, with: &device)
        if f.draws.isEmpty { return }
        let t = try device.makeTexture(width: last.width, height: last.height, format: format)
        if let past { old.append((past, copies.count)) }
        past = t
        // It has to be there before the pictures of letters and lines in it are others. That takes some milliseconds, once.
        try device.wait(for: device.submit(f.before + [GPUPass(target: t, clearColor: .zero, draws: f.draws)]))
    }

    /// What to draw at a time on something `width` by `height` pixels large.
    public mutating func draw(at time: Double, width: Int, height: Int, with device: inout Device) throws(GPUError) -> Frame {
        sent = 0
        last = (time, width, height)
        for i in retired.indices { retired[i].frames &-= 1 }
        while let i = retired.firstIndex(where: { $0.frames < 0 }) { device.release(retired.remove(at: i).buffer) }

        for i in old.indices { old[i].frames &-= 1 }
        while let i = old.firstIndex(where: { $0.frames < 0 }) { device.release(old.remove(at: i).texture) }

        try sendFilms(at: time, with: &device)
        let stride = MemoryLayout<Instance.Record>.stride, count = composition.instances.count
        if count == 0 { return Frame() }
        turn = (turn &+ 1) % copies.count
        var copy = copies[turn]
        if (copy.buffer?.byteCount ?? 0) < count &* stride {
            if let old = copy.buffer { retired.append((old, copies.count)) }
            copy.buffer = try device.makeBuffer(byteCount: max(1024, count &* 3 / 2) &* stride)
            copy.stale = 0..<count
        }
        guard let buffer = copy.buffer else { throw .outOfMemory }
        if let s = copy.stale?.clamped(to: 0..<count), !s.isEmpty {
            try device.write(composition.instances.span.bytes.extracting(s.lowerBound &* stride..<s.upperBound &* stride), to: buffer, at: s.lowerBound &* stride)
            sent &+= s.count &* stride
        }
        copy.stale = nil
        copies[turn] = copy

        let moment = composition.moment(at: time), records = moment.spaceWords
        let table = try spaces.next(records.span.bytes, with: &device)
        sent &+= records.count &* MemoryLayout<SpaceRecord.Words>.stride

        let light = composition.table(moment), lit = try lights.next(light.all.span.bytes, with: &device)
        sent &+= light.all.count &* MemoryLayout<SIMD4<Float>>.stride

        // What is behind floating glass, a quarter as wide and high. That is a sixteenth of the pixels, and nobody sees it sharp.
        var frame = Frame()
        frame.isMoving = moment.isMoving
        let ends = moment.frosts, grain = 4
        if !ends.isEmpty { try makeFrosts(ends.count, SIMD2((width &+ grain &- 1) / grain, (height &+ grain &- 1) / grain), with: &device) }
        let none = [SIMD4<Float>](repeating: .zero, count: 4)
        func arguments(grain: Int, frosts count: Int) throws(GPUError) -> (GPUArguments, [GPUTexture]) {
            var a = GPUArguments()
            a.append(buffer.address); a.append(table.address); a.append(lit.address)
            a.append(SIMD2(Float(width), Float(height))); a.append(Float(grain))
            for start in light.starts { a.append(start) }
            for i in 0..<Shader.films { for m in i < films.count ? films[i]?.mixes ?? none : none { a.append(m) } }
            let seen: [GPUTexture?] = frosts[..<count].map { $0.whole }
            // Places without a texture are never read.
            let planes = (0..<Shader.films).flatMap { i -> [GPUTexture?] in i < films.count && films[i] != nil ? films[i]!.planes : [nil, nil, nil] }
            for (list, places) in [(masks, Shader.pages), (colors, Shader.colorPages), (seen, 3), (planes, planes.count)] {
                for i in 0..<places {
                    if i < list.count, let t = list[i] { a.append(try device.address(of: t)) } else { a.append(GPUAddress(rawValue: 0)) }
                }
            }
            // Bound textures go by their place, so that gaps have to be filled.
            var all = masks
            if !colors.isEmpty || count > 0 { while all.count < Shader.pages { all.append(nil) }; all += colors }
            if count > 0 || !films.isEmpty { while all.count < Shader.pages &+ Shader.colorPages { all.append(nil) }; all += seen }
            if !films.isEmpty { while all.count < Shader.pages &+ Shader.colorPages &+ 3 { all.append(nil) }; all += isBound ? Array(planes[..<(Shader.boundFilms &* 3)]) : planes }
            a.align(to: 16)
            let any = all.first { $0 != nil } ?? nil
            return (a, all.compactMap { $0 ?? any })
        }
        for (i, end) in ends.enumerated() {
            let (a, textures) = try arguments(grain: grain, frosts: i), t = frosts[i]
            let draw = GPUDraw(small, instanceCount: end, arguments: a, buffers: [buffer, table, lit], textures: textures)
            frame.before.append(GPUPass(target: t.painted, clearColor: .zero, draws: [draw]))
            let pixel = SIMD2<Float>(1, 1) / SIMD2<Float>(frostSize)
            for (from, to, step) in [(t.painted, t.half, SIMD2(pixel.x, 0)), (t.half, t.whole, SIMD2(0, pixel.y))] {
                var b = GPUArguments()
                b.append(step); b.append(8 * composition.scale / Float(grain))
                b.append(UInt32(step.y == 0 ? 1 : 0)); b.append(try device.address(of: from))
                frame.before.append(GPUPass(target: to, clearColor: .zero, draws: [GPUDraw(blur, instanceCount: 1, arguments: b, textures: [from])]))
            }
        }
        let (all, textures) = try arguments(grain: 1, frosts: ends.count)
        frame.draws = [GPUDraw(pipeline, instanceCount: count, arguments: all, buffers: [buffer, table, lit], textures: textures)]
        if let t = past {
            if let w = composition.wipe, !w.isDone(at: time) {
                let s = w.state(at: time, width: Float(width), height: Float(height))
                var b = GPUArguments()
                b.append(SIMD2(Float(width), Float(height))); b.append(s.place); b.append(s.radius); b.append(s.opacity)
                b.append(composition.scale); b.append(Float(0)); b.append(try device.address(of: t))
                frame.draws.append(GPUDraw(wipe, instanceCount: 1, arguments: b, textures: [t]))
                frame.isMoving = true
            } else { old.append((t, copies.count)); past = nil }
        }
        return frame
    }

    private mutating func makeFrosts(_ count: Int, _ size: SIMD2<Int>, with device: inout Device) throws(GPUError) {
        if size != frostSize {
            for f in frosts { old.append((f.painted, copies.count)); old.append((f.half, copies.count)); old.append((f.whole, copies.count)) }
            frosts = []; frostSize = size
        }
        while frosts.count < count {
            func make() throws(GPUError) -> GPUTexture { try device.makeTexture(width: size.x, height: size.y, format: .rgba16Float) }
            frosts.append((try make(), try make(), try make()))
        }
    }

    private mutating func send(_ p: Delivery.Patch, pageSize size: Int, with device: inout Device) throws(GPUError) {
        while (p.isColor ? colors.count : masks.count) <= p.page { if p.isColor { colors.append(nil) } else { masks.append(nil) } }
        let known = p.isColor ? colors[p.page] : masks[p.page]
        let texture = if let known { known } else { try device.makeTexture(width: size, height: size, format: p.isColor ? .rgba8 : .r8) }
        if p.isColor { colors[p.page] = texture } else { masks[p.page] = texture }
        try device.write(p.pixels.span, bytesPerRow: p.width &* (p.isColor ? 4 : 1), to: texture, x: p.x, y: p.y, width: p.width, height: p.height)
        sent &+= p.pixels.count
    }
}
