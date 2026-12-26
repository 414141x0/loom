// LoomBench: draws pages into files, and measures.
//
//   LoomBench picture <file.png> [height of the sun] [rtl] [open] [narrow] [basics]
//   LoomBench speed
//   LoomBench again <one|front|views|state|build|all>       one case, over and over, for a profiler
//   LoomBench paced <list|sky|glass|frost> [frames a second]  as on a screen, for Tools/gpuwatch.c

import Foundation
import FontCore
import FontGraphics
import FontLayout
import FontSystem
import GPU
import GPUMetal
import Loom
import LoomFlow
import LoomGPU
import LoomLight
import LoomViews

let words = CommandLine.arguments

func save(_ pixels: [UInt8], _ w: Int, _ h: Int, _ path: String) throws {
    let png = PNG.encode(Bitmap(width: w, height: h, pixels: pixels))
    try Data(png).write(to: URL(fileURLWithPath: path))
}

switch words.dropFirst().first {
case "picture":
    let s = Settings()
    var ui = words.contains("basics") ? UI(fonts: systemFonts) { ui in ui.show { Basics() } } : UI(fonts: systemFonts, everything(s))
    let sun = words.dropFirst(3).compactMap { Double($0) }
    if let a = sun.first { ui.setDaylight(Daylight(sun: Sun(altitude: a, azimuth: sun.count > 1 ? sun[1] : a < 25 ? 250 : 170))) }
    let wide = words.contains("narrow") ? 390 : 900
    if words.contains("rtl") { ui.setLocale(Locale("ar")) }
    if words.contains("open") { ui.edit { $0[s.open] = true } }
    var gpu = try MetalDevice()
    var renderer = try Renderer(&gpu, target: .rgba8)
    ui.update(width: Float(wide), height: 700, scale: 2, time: 0)
    for t in 1...3 { ui.update(width: Float(wide), height: 700, scale: 2, time: Double(t)) }
    let target = try gpu.makeTexture(width: wide * 2, height: 1400, format: .rgba8)
    let frame = try renderer.draw(&ui.display, width: wide * 2, height: 1400, with: &gpu)
    try gpu.wait(for: gpu.submit(frame.before + [GPUPass(target: target, clearColor: .zero, draws: frame.draws)]))
    let pixels = try gpu.pixels(of: target)
    print(ui.work, "instances", ui.display.instances.count, "GPU ms", gpu.lastDuration * 1000)
    try save(pixels, wide * 2, 1400, words[2])
case "speed": try speed()
case "again": again(words.dropFirst(2).first ?? "one")
case "paced": try paced(words.dropFirst(2).first ?? "glass", Double(words.dropFirst(3).first ?? "") ?? 120)
default: print("picture or speed")
}
