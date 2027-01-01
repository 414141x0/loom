// LoomBench: draws pages into files, and measures.
//
//   LoomBench picture <file.png> [page] [dark] [sun=<height>] [rtl] [narrow] [high=<points>] [press=<label>]… [over=<label>] [wipe=<seconds>] [at=<seconds after that>]
//   LoomBench speed [classic]                               with Metal as it was before version 4
//   LoomBench again <one|front|views|state|build|all>       one case, over and over, for a profiler
//   LoomBench paced <list|sky|glass|frost> [frames a second]  as on a screen, for Tools/gpuwatch.c

import Foundation
import FontCore
import FontGraphics
import FontLayout
import FontSystem
import GPU
import GPUMetal
import ImageCodecs
import Loom
import LoomFlow
import LoomApple
import LoomGPU
import LoomLayout
import LoomLight
import LoomViews

let words = CommandLine.arguments

/// Something to draw on.
struct Easel: ~Copyable {
    let gpu: MetalDevice
    var renderer: Renderer<MetalDevice>, delivery = Delivery()
    let target: GPUTexture, width: Int, height: Int
    init(_ width: Int, _ height: Int) throws {
        let g = try MetalDevice(metal4: !words.contains("classic"))
        let r = try Renderer(g, target: .rgba8), t = try g.makeTexture(width: width, height: height, format: .rgba8)
        gpu = g; renderer = r; target = t; self.width = width; self.height = height
    }
    /// What a painter does for a frame. Returns what is left for the GPU.
    mutating func prepare(_ ui: inout UI, at time: Double) throws -> [GPUPass] {
        ui.display.hand(over: &delivery)
        try renderer.take(&delivery)
        let f = try renderer.draw(at: time, width: width, height: height)
        return f.before + [GPUPass(target: target, clearColor: .zero, draws: f.draws)]
    }
    /// Lets the GPU do it. Returns how long that took, in milliseconds.
    mutating func finish(_ passes: [GPUPass]) throws -> Double { try gpu.wait(for: gpu.submit(passes)); return gpu.lastDuration * 1000 }
}

switch words.dropFirst().first {
case "picture":
    func option(_ name: String) -> [String] { words.filter { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) } }
    let page = words.dropFirst(3).first { gallery[$0] != nil } ?? "everything"
    var ui = UI(fonts: systemFonts, gallery[page]!)
    if words.contains("dark") { ui.setLighting(.dark) }
    if let a = option("sun").compactMap({ Double($0) }).first {
        let d = Daylight(sun: Sun(altitude: a, azimuth: a < 25 ? 250 : 170))
        ui.setDaylight(d); ui.setLighting(Lighting(d))
    }
    if words.contains("rtl") { ui.setLocale(Locale("ar")) }
    let isPhone = words.contains("narrow") || words.contains("phone"), wide = isPhone ? 390 : 900, high = option("high").compactMap { Int($0) }.first ?? (isPhone ? 844 : 700)
    // The camera above, and the line below.
    if words.contains("phone") { ui.setInsets(Edges(top: 59, bottom: 34)) }
    var easel = try Easel(wide * 2, high * 2), time = 0.0
    func frame(_ t: Double) { time = t; ui.update(width: Float(wide), height: Float(high), scale: 2, time: t) }
    for t in 0...3 { frame(Double(t)) }
    for label in option("press") {
        let all = ui.outline().elements.filter { $0.label == label }
        guard let e = all.first(where: { $0.role == .button }) ?? all.first else { print("There is no \(label)"); continue }
        _ = ui.apply(Command(e.id, .press, by: .person)); frame(time + 1.0 / 120); frame(time + 1)
        if label == option("press").last, let after = option("at").compactMap({ Double($0) }).first { time += after - 1 }
    }
    if let label = option("over").first, let e = ui.outline().elements.first(where: { $0.label == label }) {
        ui.pointer(.moved, x: e.frame.x + e.frame.width / 2, y: e.frame.y + e.frame.height / 2); frame(time + 1.0 / 120); frame(time + 1)
    }
    if let after = option("wipe").compactMap({ Double($0) }).first {
        _ = try easel.finish(easel.prepare(&ui, at: time))
        ui.pointer(.down, x: 200, y: 160); ui.pointer(.up, x: 200, y: 160)
        ui.setLighting(ui.lighting.isDark ? .light : .dark, wipes: true)
        frame(time)
        try easel.gpu.wait(for: easel.gpu.submit(easel.prepare(&ui, at: time)))
        time += after
    }
    if words.contains("outline") { for e in ui.outline().elements { print(String(repeating: "  ", count: Int(e.depth)), e.role, e.label, e.frame) } }
    print(ui.work, "instances", ui.display.instances.count, "GPU ms", try easel.finish(easel.prepare(&ui, at: time)))
    let png = PNG.encode(Bitmap(width: easel.width, height: easel.height, pixels: try easel.gpu.pixels(of: easel.target)))
    try Data(png).write(to: URL(fileURLWithPath: words[2]))
case "speed": try speed()
case "reading": reading()
case "again": again(words.dropFirst(2).first ?? "one")
case "paced": try paced(words.dropFirst(2).first ?? "glass", Double(words.dropFirst(3).first ?? "") ?? 120)
default: print("picture or speed")
}
