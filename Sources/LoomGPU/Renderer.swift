// LoomGPU/Renderer.swift
// Sends to the GPU what is new, and draws everything with one call.

public import GPU
public import Loom

/// Draws an interface.
///
///     let frame = try renderer.draw(&ui.display, width: 1600, height: 1200, with: &gpu)
///
/// The GPU keeps a copy of the instances for each frame it may be behind. Each is brought up to date with what has changed since it was used last.
public struct Renderer<Device: GPUDevice>: ~Copyable {
    private struct Copy { var buffer: GPUBuffer?, stale: Range<Int>? }

    private let pipeline: GPUPipeline, small: GPUPipeline, blur: GPUPipeline
    /// Pictures of what is behind floating glass: as they are painted, blurred along one way, and blurred along both.
    private var frosts: [(painted: GPUTexture, half: GPUTexture, whole: GPUTexture)] = [], frostSize = SIMD2(0, 0)
    private var lights: GPUFrameBuffer
    private var copies: [Copy]
    private var turn = 0
    private var spaces: GPUFrameBuffer
    private var masks: [GPUTexture?] = [], colors: [GPUTexture?] = []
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
        pipeline = whole; small = quarter; blur = soft
        lights = GPUFrameBuffer(framesInFlight: framesInFlight)
        copies = [Copy](repeating: Copy(buffer: nil, stale: nil), count: framesInFlight)
        spaces = GPUFrameBuffer(framesInFlight: framesInFlight)
    }

    /// What there is to do for a frame.
    public struct Frame: Sendable {
        /// Small pictures that have to be there first. Most of the time, there are none.
        public var before: [GPUPass] = []
        /// Everything else, in one pass that need not be cleared: the first instance covers it.
        public var draws: [GPUDraw] = []
        public init() {}
    }

    /// What to draw on something `width` by `height` pixels large.
    public mutating func draw(_ display: inout DisplayList, width: Int, height: Int, with device: inout Device) throws(GPUError) -> Frame {
        sent = 0
        try sendAtlas(&display, with: &device)
        for i in retired.indices { retired[i].frames &-= 1 }
        while let i = retired.firstIndex(where: { $0.frames < 0 }) { device.release(retired.remove(at: i).buffer) }

        for i in old.indices { old[i].frames &-= 1 }
        while let i = old.firstIndex(where: { $0.frames < 0 }) { device.release(old.remove(at: i).texture) }

        let stride = MemoryLayout<Instance.Record>.stride, count = display.instances.count
        if count == 0 { return Frame() }
        if let c = display.takeChangedInstances() {
            for i in copies.indices {
                copies[i].stale = copies[i].stale.map { min($0.lowerBound, c.lowerBound)..<max($0.upperBound, c.upperBound) } ?? c
            }
        }
        turn = (turn &+ 1) % copies.count
        var copy = copies[turn]
        if (copy.buffer?.byteCount ?? 0) < count &* stride {
            if let old = copy.buffer { retired.append((old, copies.count)) }
            copy.buffer = try device.makeBuffer(byteCount: max(1024, count &* 3 / 2) &* stride)
            copy.stale = 0..<count
        }
        guard let buffer = copy.buffer else { throw .outOfMemory }
        if let s = copy.stale?.clamped(to: 0..<count), !s.isEmpty {
            let all = display.instances
            try device.write(all.span.bytes.extracting(s.lowerBound &* stride..<s.upperBound &* stride), to: buffer, at: s.lowerBound &* stride)
            sent &+= s.count &* stride
        }
        copy.stale = nil
        copies[turn] = copy

        let records = display.spaceWords
        let table = try spaces.next(records.span.bytes, with: &device)
        sent &+= records.count &* MemoryLayout<SpaceRecord.Words>.stride

        let light = display.lightWords, lit = try lights.next(light.all.span.bytes, with: &device)
        sent &+= light.all.count &* MemoryLayout<SIMD4<Float>>.stride

        // What is behind floating glass, a quarter as wide and high. That is a sixteenth of the pixels, and nobody sees it sharp.
        var frame = Frame()
        let ends = display.frosts, grain = 4
        if !ends.isEmpty { try makeFrosts(ends.count, SIMD2((width &+ grain &- 1) / grain, (height &+ grain &- 1) / grain), with: &device) }
        func arguments(grain: Int, frosts count: Int) throws(GPUError) -> (GPUArguments, [GPUTexture]) {
            var a = GPUArguments()
            a.append(buffer.address); a.append(table.address); a.append(lit.address)
            a.append(SIMD2(Float(width), Float(height))); a.append(Float(grain))
            a.append(UInt32(light.materials)); a.append(UInt32(light.panes)); a.append(UInt32(0))
            let seen: [GPUTexture?] = frosts[..<count].map { $0.whole }
            // Places without a texture are never read.
            for (list, places) in [(masks, Shader.pages), (colors, Shader.colorPages), (seen, 3)] {
                for i in 0..<places {
                    if i < list.count, let t = list[i] { a.append(try device.address(of: t)) } else { a.append(GPUAddress(rawValue: 0)) }
                }
            }
            // Bound textures go by their place, so that gaps have to be filled.
            var all = masks
            if !colors.isEmpty || count > 0 { while all.count < Shader.pages { all.append(nil) }; all += colors }
            if count > 0 { while all.count < Shader.pages &+ Shader.colorPages { all.append(nil) }; all += seen }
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
                b.append(step); b.append(8 * display.view.scale / Float(grain))
                b.append(UInt32(step.y == 0 ? 1 : 0)); b.append(try device.address(of: from))
                frame.before.append(GPUPass(target: to, clearColor: .zero, draws: [GPUDraw(blur, instanceCount: 1, arguments: b, textures: [from])]))
            }
        }
        let (all, textures) = try arguments(grain: 1, frosts: ends.count)
        frame.draws = [GPUDraw(pipeline, instanceCount: count, arguments: all, buffers: [buffer, table, lit], textures: textures)]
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

    private mutating func sendAtlas(_ display: inout DisplayList, with device: inout Device) throws(GPUError) {
        let size = display.atlasSize
        for c in display.takeAtlasChanges() {
            let bytes = c.isColor ? 4 : 1
            while (c.isColor ? colors.count : masks.count) <= c.page { if c.isColor { colors.append(nil) } else { masks.append(nil) } }
            let known = c.isColor ? colors[c.page] : masks[c.page]
            let texture = if let known { known } else { try device.makeTexture(width: size, height: size, format: c.isColor ? .rgba8 : .r8) }
            if c.isColor { colors[c.page] = texture } else { masks[c.page] = texture }
            var pixels: [UInt8] = []
            pixels.reserveCapacity(c.width &* c.height &* bytes)
            display.withAtlasPage(c.page, isColor: c.isColor) { page in
                for y in c.y..<c.y &+ c.height {
                    let start = (y &* size &+ c.x) &* bytes
                    for i in start..<start &+ c.width &* bytes { pixels.append(page[i]) }
                }
            }
            try device.write(pixels.span, bytesPerRow: c.width &* bytes, to: texture, x: c.x, y: c.y, width: c.width, height: c.height)
            sent &+= pixels.count
        }
    }
}
