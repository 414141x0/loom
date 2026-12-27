// LoomApple/Stage.swift
// Paints, on a thread of its own.

import FontGraphics
import GPU
import GPUMetal
import Loom
import LoomGPU
import LoomSystem
import Metal
import QuartzCore
import Synchronization

/// What is painted on, and all that is needed for it.
///
/// The interface is made on the main actor. What is new in it goes into a letterbox, and from then on, it moves by itself: whatever the
/// program does meanwhile, the next frame is painted in time. Neither of both ever waits until the other is done with a frame.
///
/// Links and layers of the system aren't `Sendable`, so that the compiler can't tell who uses them. Here, one rule does: everything under
/// “On the painter” is only used there, and is stopped by a check if it isn't. The way there is ``call(_:with:isWaiting:)``.
nonisolated final class Stage: NSObject {
    /// Belongs to the main thread, but for the drawables that the painter takes from it, which any thread may do.
    let layer = CAMetalLayer()
    private let letterbox = Mutex(Delivery())
    /// Whether the interface has to do something with every frame, and whether the painter sleeps.
    private let wantsTicks = Atomic(false), isAsleep = Atomic(true)
    private let painted = Atomic(0), painter: Painter
    /// Tells the main actor that a frame has passed, for what only it can do little by little.
    let ticks: AsyncStream<Void>
    private let tick: AsyncStream<Void>.Continuation

    init(_ painter: Painter) {
        self.painter = painter
        (ticks, tick) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
        layer.device = MTLCreateSystemDefaultDevice()
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = true
    }

    // MARK: - On the main thread

    /// How many frames were painted since the beginning.
    var frames: Int { painted.load(ordering: .relaxed) }

    func start(_ link: CADisplayLink) { call(#selector(begin), with: link) }
    func stop() { call(#selector(end)) }

    /// Takes over what is new in an interface, or only whether it wants to hear of frames.
    func take(_ display: inout DisplayList, isFollowed: Bool, isNew: Bool) {
        if isNew { letterbox.withLock { display.hand(over: &$0) } }
        wantsTicks.store(isFollowed, ordering: .relaxed)
        if (isNew || isFollowed) && isAsleep.load(ordering: .sequentiallyConsistent) { call(#selector(wake)) }
    }

    /// Has a frame painted at once, and shows it together with what the system changes about the window.
    func paintNow() {
        layer.presentsWithTransaction = true
        call(#selector(hold), isWaiting: true)
        if let (commands, drawable) = held { held = nil; commands.waitUntilScheduled(); drawable.present() }
        layer.presentsWithTransaction = false
    }

    /// What can be seen now, as pixels. This waits until it is painted.
    func picture() -> Bitmap? { call(#selector(copyFrame), isWaiting: true); defer { copied = nil }; return copied }

    /// Does something on the painter, after all that it was told before.
    private func call(_ what: Selector, with link: CADisplayLink? = nil, isWaiting: Bool = false) {
        perform(what, on: painter, with: link, waitUntilDone: isWaiting, modes: [RunLoop.Mode.common.rawValue])
    }

    // MARK: - On the painter

    /// All that needs the GPU.
    private final class Tools {
        var gpu: MetalDevice, renderer: Renderer<MetalDevice>
        let queue: any MTLCommandQueue
        init() throws {
            var g = try MetalDevice()
            guard let q = g.device.makeCommandQueue() else { throw GPUError.outOfMemory }
            renderer = try Renderer(&g)
            gpu = g; queue = q
        }
    }
    private var tools: Tools?, link: CADisplayLink?
    /// Whether what was painted last was still moving.
    private var isMoving = true
    /// A frame that the main thread will show. It waits meanwhile.
    private var held: (any MTLCommandBuffer, any CAMetalDrawable)?
    /// Frames that the GPU still draws. The renderer has memory for three.
    private let behind = Count()
    private final class Count: Sendable { let value = Atomic(0) }

    /// A frame that somebody has asked for. The main thread waits meanwhile.
    private var copied: Bitmap?
    @objc private func copyFrame() {
        check()
        let size = layer.drawableSize, w = Int(size.width), h = Int(size.height), time = Clock.uptime
        guard let tools, w > 0, h > 0 else { return }
        letterbox.withLock { d in if !d.isEmpty { try? tools.renderer.take(&d, with: &tools.gpu); isMoving = true } }
        guard let t = try? tools.gpu.makeTexture(width: w, height: h, format: .bgra8), let f = try? tools.renderer.draw(at: time, width: w, height: h, with: &tools.gpu),
            let job = try? tools.gpu.submit(f.before + [GPUPass(target: t, clearColor: .zero, draws: f.draws)]) else { return }
        try? tools.gpu.wait(for: job)
        guard var p = try? tools.gpu.pixels(of: t) else { return }
        for i in stride(from: 0, to: p.count - 3, by: 4) { p.swapAt(i, i + 2) }
        copied = Bitmap(width: w, height: h, pixels: p)
    }

    private func check() { precondition(Thread.current === painter, "Only the painter may do this") }

    @objc private func begin(_ link: CADisplayLink) {
        check()
        if tools == nil { do { tools = try Tools() } catch { fatalError("This device has no GPU to draw with: \(error)") } }
        self.link?.invalidate()
        self.link = link
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .current, forMode: .common)
        isMoving = true
        isAsleep.store(false, ordering: .sequentiallyConsistent)
    }
    @objc private func end() { check(); link?.invalidate(); link = nil; isAsleep.store(true, ordering: .sequentiallyConsistent) }
    @objc private func wake() { check(); isAsleep.store(false, ordering: .sequentiallyConsistent); link?.isPaused = false }
    @objc private func hold() { check(); isMoving = true; paint(at: Clock.uptime, isHeld: true) }

    /// Is called for each frame.
    @objc func frame(_ link: CADisplayLink) {
        check()
        paint(at: link.targetTimestamp)
        let isFollowed = wantsTicks.load(ordering: .relaxed)
        if isFollowed { tick.yield() }
        // While a film plays, each frame may have another picture. Most don't, and nothing is painted then.
        if isMoving || isFollowed || tools?.renderer.isPlaying == true { return }
        // Without anything to do there are no frames, and the processor sleeps. Something may have come in just now: who puts it in after
        // this sees that the painter sleeps, and what came before is seen here.
        isAsleep.store(true, ordering: .sequentiallyConsistent)
        if letterbox.withLock({ $0.isEmpty }) { link.isPaused = true } else { isAsleep.store(false, ordering: .sequentiallyConsistent) }
    }

    /// Paints what can be seen at a time, if that is something else than before.
    private func paint(at time: Double, isHeld: Bool = false) {
        guard let tools else { return }
        let isNew = letterbox.withLock { d in
            if d.isEmpty { return false }
            try? tools.renderer.take(&d, with: &tools.gpu)
            return true
        }
        // What has just come to rest is painted once more, exactly where it belongs.
        guard isNew || isMoving || tools.renderer.isMoving(at: time) || tools.renderer.hasNewPicture(at: time) else { return }
        isMoving = true
        // The GPU is behind. Better the next frame than a queue of old ones.
        guard behind.value.load(ordering: .acquiring) < 3, let drawable = layer.nextDrawable(), let commands = tools.queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        // The old picture isn't loaded into the tiles: the canvas covers all of them.
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let f = try? tools.renderer.draw(at: time, width: drawable.texture.width, height: drawable.texture.height, with: &tools.gpu) else { return }
        try? tools.gpu.encode(f.before, into: commands)
        if let encoder = commands.makeRenderCommandEncoder(descriptor: pass) {
            for d in f.draws { try? tools.gpu.encode(d, into: encoder) }
            encoder.endEncoding()
        }
        behind.value.add(1, ordering: .relaxed)
        commands.addCompletedHandler { [behind] _ in behind.value.subtract(1, ordering: .releasing) }
        if isHeld { held = (commands, drawable) } else { commands.present(drawable) }
        commands.commit()
        isMoving = f.isMoving
        painted.add(1, ordering: .relaxed)
    }
}

/// The thread on which all windows are painted.
nonisolated final class Painter: Thread {
    @MainActor static let shared: Painter = {
        let t = Painter()
        t.name = "Loom painter"; t.qualityOfService = .userInteractive
        t.start()
        return t
    }()
    override func main() {
        // With nothing in it, a run loop would end at once.
        RunLoop.current.add(Port(), forMode: .common)
        while true { CFRunLoopRun() }
    }
}
