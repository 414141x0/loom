// LoomApple/Surface.swift
// An interface on a Metal layer: what all of Apple's platforms have in common.

import Dispatch
import Foundation
import FontLayout
import FontSystem
import GPU
import GPUMetal
public import Loom
import LoomFlow
import LoomGPU
import LoomLight
import Metal
import QuartzCore

@MainActor public final class Surface {
    public var ui: UI
    let layer = CAMetalLayer()
    private let gpu: MetalDevice, queue: any MTLCommandQueue
    private var renderer: Renderer<MetalDevice>
    /// As many frames as the renderer has memory for.
    private let slots = DispatchSemaphore(value: 3)
    /// Asks for a frame.
    var wake: () -> Void = {}
    /// Called after what can be told about has changed.
    var changed: () -> Void = {}
    private var told: UInt32 = 0
    /// An update was made that hasn't been drawn.
    var isPending = false
    private(set) var width: Float = 0, height: Float = 0, scale: Float = 1
    /// Points of the platform in a point of the interface. Everything grows with it, and stays sharp.
    private(set) var zoom: Float = 1
    /// Hours that are added to the real time, for those who want to see another one.
    var shift: Cell<Float>?
    private var lit = (time: -1e9, shift: Float(0))
    /// Called when day becomes night, or the other way round.
    var turned: (_ isDay: Bool) -> Void = { _ in }

    /// How long the last frame took this thread, in seconds.
    public private(set) var frameTime = 0.0

    init(_ body: @escaping (inout UI) -> Void) throws {
        ui = UI(fonts: Self.fonts, body)
        var g = try MetalDevice()
        let r = try Renderer(&g)
        guard let q = g.device.makeCommandQueue() else { throw GPUError.outOfMemory }
        gpu = g; renderer = r; queue = q
        layer.device = g.device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = true
        ui.flow.wake = { [weak self] in MainActor.assumeIsolated { self?.wake() } }
    }

    static func fonts(_ t: Typeface) -> FontCascade {
        let names = switch t.family { case .system: ["SF Pro", "Helvetica Neue"]; case .monospaced: ["SF Mono", "Menlo"]; case .serif: ["New York", "Times New Roman"] }
        guard let c = SystemFonts.shared.cascade(names, FontQuery(weight: Float(t.weight), isItalic: t.isItalic)) else { fatalError("This system has no fonts") }
        return c
    }

    func resize(width: Double, height: Double, scale: Double, zoom: Double = 1) {
        self.width = Float(width / zoom); self.height = Float(height / zoom); self.scale = Float(scale * zoom); self.zoom = Float(zoom)
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: max(1, width * scale), height: max(1, height * scale))
    }

    /// Lets the sky be that of now. The sun moves a quarter of a degree in a minute, which is as fine as anybody sees.
    func followSun() {
        let now = Date().timeIntervalSince1970, shift = shift?.value ?? 0
        if (now - lit.time).magnitude < 60, shift == lit.shift { return }
        let isFirst = lit.time < 0, wasDay = ui.daylight.isDay
        lit = (now, shift)
        ui.setDaylight(Daylight(at: now + Double(shift) * 3600, from: Self.place))
        if isFirst || ui.daylight.isDay != wasDay { turned(ui.daylight.isDay) }
    }
    /// About where this is, without asking anybody: the city that the time zone is named after.
    static let place: Place = {
        let zone = TimeZone.current
        if let table = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8) {
            for line in table.split(separator: "\n") where line.first != "#" {
                let parts = line.split(separator: "\t")
                if parts.count >= 3, parts[2] == zone.identifier, let p = Place(iso6709: parts[1]) { return p }
            }
        }
        // Noon is when the sun is over the middle of the zone.
        return Place(latitude: 40, longitude: (Double(zone.secondsFromGMT()) - zone.daylightSavingTimeOffset()) / 240)
    }()

    /// A length or place of the platform in the interface, and back.
    func inside(_ v: Double) -> Float { Float(v) / zoom }
    func outside(_ v: Float) -> Double { Double(v * zoom) }
    func outside(_ f: UI.Frame) -> CGRect { CGRect(x: outside(f.x), y: outside(f.y), width: outside(f.width), height: outside(f.height)) }

    /// Changes something, and shows it with the next frame.
    @discardableResult func with<R>(_ body: (inout UI) -> R) -> R { defer { wake() }; return body(&ui) }

    var needsFrame: Bool { isPending || ui.needsUpdate || ui.isMoving || ui.width != width || ui.height != height || ui.scale != scale }

    /// Brings the interface up to date. Returns whether it looks different.
    @discardableResult func update(at time: Double) -> Bool {
        let isOther = ui.update(width: width, height: height, scale: scale, time: time)
        if ui.epoch != told { told = ui.epoch; changed() }
        return isOther
    }

    /// Updates and draws a frame.
    /// - Parameter time: When it will be seen.
    func draw(at time: Double) {
        guard width > 0, height > 0 else { return }
        let start = CACurrentMediaTime()
        followSun()
        // Nothing new: the last picture stays.
        guard update(at: time) || isPending else { return }
        isPending = false
        slots.wait()
        guard let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else { slots.signal(); return }
        let pass = MTLRenderPassDescriptor(), slots = slots
        pass.colorAttachments[0].texture = drawable.texture
        // The old picture isn't loaded into the tiles, and the sky covers all of them.
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        commands.addCompletedHandler { _ in slots.signal() }
        var device = gpu
        if let frame = try? renderer.draw(&ui.display, width: drawable.texture.width, height: drawable.texture.height, with: &device) {
            try? device.encode(frame.before, into: commands)
            if let encoder = commands.makeRenderCommandEncoder(descriptor: pass) {
                for d in frame.draws { try? device.encode(d, into: encoder) }
                encoder.endEncoding()
            }
        }
        frameTime = CACurrentMediaTime() - start
        if layer.presentsWithTransaction { commands.commit(); commands.waitUntilScheduled(); drawable.present() } else { commands.present(drawable); commands.commit() }
    }
}
