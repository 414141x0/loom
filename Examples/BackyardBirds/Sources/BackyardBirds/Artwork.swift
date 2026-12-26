// Pictures, put together from sheets that lie on each other and are painted over.

import Foundation
import Loom
import LoomViews
import VectorSymbols

/// Photos that come with the program. Each is read when it is first needed.
enum Art {
    private static var known: [String: Photo] = [:]
    static func photo(_ name: String) -> Photo {
        if let p = known[name] { return p }
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Art"), let d = try? Data(contentsOf: url), let p = Photo(png: [UInt8](d)) else {
            fatalError("There is no picture \(name)")
        }
        known[name] = p
        return p
    }
}

struct BirdArtwork: View, Hashable {
    let species: Species, plumage: Plumage
    /// Which way it looks.
    var looksBack = false
    init(_ b: Bird, looksBack: Bool = false) { species = b.species; plumage = b.plumage; self.looksBack = looksBack }
    var body: some View {
        ZStack {
            ForEach(species.parts, id: { $0.name }) { part in
                Image(Art.photo("Birds-Bird \(species.rawValue)-\(part.name)")).scaledToFit().colorMultiply(part.tone(plumage).color)
            }
        }
        .mirrored(!looksBack)
    }
}
struct PlantArtwork: View, Hashable {
    let species: PlantSpecies, variant: Int
    init(_ p: Plant) { species = p.species; variant = p.variant }
    private var plant: some View { Image(Art.photo("Plants-Plant \(species.rawValue)-Variant \(variant + 1)")).scaledToFit() }
    private var pot: some View { Image(Art.photo("Plants-Plant \(species.rawValue)-Pot")).scaledToFit() }
    var body: some View { ZStack { if species.potIsBehind { pot; plant } else { plant; pot } } }
}

/// The light at a time of day.
struct Light: Hashable {
    var top: Tone, bottom: Tone, silhouette: Tone, tint: Tone
    private static let night = Light(top: Tone(231, 0.57, 0.85), bottom: Tone(245, 0.41, 1), silhouette: Tone(243, 0.45, 0.90), tint: Tone(245, 0.22, 1))
    private static let sunrise = Light(top: Tone(31, 0.4, 0.99), bottom: Tone(48, 0.31, 1), silhouette: Tone(31, 0.32, 0.94), tint: Tone(31, 0.15, 1))
    private static let morning = Light(top: Tone(185, 0.39, 0.95), bottom: Tone(186, 0.37, 0.9), silhouette: Tone(185, 0.44, 0.85), tint: .white)
    private static let afternoon = Light(top: Tone(216, 0.62, 1), bottom: Tone(205, 0.32, 1), silhouette: Tone(216, 0.60, 1), tint: .white)
    private static let sunset = Light(top: Tone(286, 0.28, 1), bottom: Tone(360, 0.42, 1), silhouette: Tone(322, 0.34, 0.95), tint: Tone(288, 0.13, 1))
    private static func whole(_ hour: Int) -> Light { switch hour % 24 { case 6: sunrise; case 7..<12: morning; case 12..<20: afternoon; case 20: sunset; default: night } }

    private init(top: Tone, bottom: Tone, silhouette: Tone, tint: Tone) { self.top = top; self.bottom = bottom; self.silhouette = silhouette; self.tint = tint }
    /// - Parameter hour: It goes over into the next one little by little.
    init(at hour: Double) {
        let a = Light.whole(Int(hour)), b = Light.whole(Int(hour) + 1), k = hour - hour.rounded(.down)
        self.init(top: a.top.blended(with: b.top, k), bottom: a.bottom.blended(with: b.bottom, k), silhouette: a.silhouette.blended(with: b.silhouette, k), tint: a.tint.blended(with: b.tint, k))
    }
}

/// A bird in a round frame.
struct BirdPortrait: View {
    let bird: Bird
    var inset: Float = 6
    var body: some View {
        let l = Light(at: bird.hour)
        BirdArtwork(bird).padding(inset).styled(Circle().fill(l.top.color.blended(with: l.bottom.color, 0.5).opacity(0.8)))
    }
}
extension View {
    /// Puts a shape behind it that is as large as it is.
    func styled(_ shape: some View) -> some View { background { shape } }
}

extension Symbol {
    static let bird = Symbol("bird", "M3 11.4 L6.2 9.6 A10 8.6 4 165 320 L20.5 14.5 L15.4 14.6 A10.4 13.2 5.2 15 95 L9.9 18.4 A11 12.4 6 100 196 | s: M10 18.6 L10 21 M13 17.6 L13 20.6 | f: O9.8 8.4 0.9")
    static let leaf = Symbol("leaf", "M5 19 A15.5 15.5 11.5 167 270 L19.5 4 A8.5 8.5 11 -24 77 Z | s: M4 20.5 L13 11")
    static let drop = Symbol("drop", "M12 3.6 L6.9 11.2 A12 14.6 6.1 214 -34 Z")
    static let fountain = Symbol("fountain", "M3.5 10 L20.5 10 A12 10 8.5 0 180 M12 18.5 L12 20.5 M8 20.5 L16 20.5 | s: M12 7 L12 3.5 M8.5 7 A6.5 7 2 0 -90 M15.5 7 A17.5 7 2 180 270")
    static let swap = Symbol("swap", "M8 4.5 L4 8.5 L8 12.5 M4 8.5 L19 8.5 | M16 11.5 L20 15.5 L16 19.5 M20 15.5 L5 15.5")
}
