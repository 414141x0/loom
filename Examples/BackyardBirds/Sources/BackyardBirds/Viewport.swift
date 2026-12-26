// A look into a backyard.

import Loom
import LoomViews

/// Where everything is in a backyard, from how wide the view is.
struct Scenery {
    let width: Float
    var height: Float { width < 150 ? 50 : width < 260 ? 120 : width < 600 ? 180 : 240 }
    var bird: Float { min(max(height * 0.45, 70), 120) }
    var fountain: Float { bird * 2 }
    var plant: Float { bird * 1.5 }
    /// How far down the feet of the bird are, the ground, and where it meets the sky.
    var feet: Float { bird * 1.3 }
    var ground: Float { feet + fountain * 0.45 }
    var horizon: Float { ground - height * 0.4 }
    /// - Parameter i: The higher, the farther from the middle and the nearer.
    func plantPlace(_ i: Int, isLeading: Bool) -> SIMD2<Float> {
        let away = fountain * 0.5 + Float(i) * plant * 0.35
        // It stands at the end of a box that is twice as high as it is wide.
        return SIMD2(width / 2 - plant / 2 + (isLeading ? -away : away), ground - plant + Float(1 - i) * height * -0.12 - plant * 0.06)
    }
}

struct Viewport: View {
    let yard: Backyard, scenery: Scenery
    init(_ y: Backyard, width: Float) { yard = y; scenery = Scenery(width: width) }

    private func silhouette(_ i: Int) -> Photo { Art.photo(i < 5 ? "Buildings-Building \(i + 1)" : "Trees-Trees \(i - 4)") }
    private func plants(_ all: [Plant], isLeading: Bool) -> some View {
        ForEach(all.indices) { i in
            let p = scenery.plantPlace(i, isLeading: isLeading), shade = 1 - 0.1 * Float(2 - i)
            PlantArtwork(all[i]).colorMultiply(Color(shade, shade, shade)).frame(width: scenery.plant, height: scenery.plant).offset(x: p.x, y: p.y)
        }
    }

    var body: some View {
        let s = scenery, hour = yard.hour + World.shared.elapsed, light = Light(at: hour)
        let far = s.fountain * 0.5, a = silhouette(yard.leadingSilhouette), b = silhouette(yard.trailingSilhouette)
        let basin = Art.photo("Fountain-\(["Terracotta", "Stone", "Marble"][yard.fountain])")
        let ground = Art.photo("Floors-Floor \(yard.floor + 1)"), k = max(s.width / Float(ground.width), (s.height - s.horizon) / Float(ground.height))
        ZStack(alignment: .topLeading) {
            Group {
                Image(a).resizable().mirrored().frame(width: far * Float(a.width) / Float(a.height), height: far).offset(y: s.horizon - far * 0.95)
                Image(b).resizable().frame(width: far * Float(b.width) / Float(b.height), height: far)
                    .offset(x: s.width - far * Float(b.width) / Float(b.height), y: s.horizon - far * 0.95)
            }
            .colorMultiply(light.silhouette.color)
            Image(ground).resizable().frame(width: Float(ground.width) * k, height: Float(ground.height) * k).offset(x: (s.width - Float(ground.width) * k) / 2, y: s.horizon)
            plants(yard.leading, isLeading: true)
            plants(yard.trailing, isLeading: false)
            Image(basin).resizable().frame(width: s.fountain, height: s.fountain * Float(basin.height) / Float(basin.width))
                .offset(x: (s.width - s.fountain) / 2, y: s.feet - s.fountain * 0.34)
            if let bird = yard.visitor {
                let size = s.bird * bird.species.scale, less = s.bird - size
                Visitor(yard: yard, bird: bird).frame(width: size, height: size).offset(x: (s.width - size) / 2, y: s.bird * 0.3 + less * 0.84)
            }
        }
        .colorMultiply(light.tint.color)
        .frame(width: s.width, height: s.height, alignment: .topLeading)
        .background(light.top.color, light.bottom.color)
        .cornerRadius(20)
        .accessibilityLabel(yard.visitor.map { "\(yard.name), with a \($0.species)" } ?? yard.name)
    }
}

/// The bird in a backyard. If it is only just coming, one sees it fly there, look around, and sit down.
private struct Visitor: View {
    let yard: Backyard, bird: Bird
    private struct Pose: Equatable { var x: Float = 0, y: Float = 0, scale = 1.0, degrees = 0.0, looksBack = false, motion = Animation.none }
    /// How far it is on its flight. `nil` is for one that has been there all the time.
    @State private var step: Int?
    init(yard: Backyard, bird: Bird) { self.yard = yard; self.bird = bird; _step = State(wrappedValue: yard.hasArrived ? nil : 0) }
    private static let away = Pose(x: 500, y: -100, scale: 0.1, degrees: 15)
    /// Where it goes, and how long it stays there.
    private static let flight: [(pose: Pose, seconds: Double)] = [
        (away, 0.25),
        (Pose(x: 50, y: -10, scale: 1.5, degrees: -25, motion: .spring(duration: 2, bounce: 0.25)), 2),
        (Pose(x: -100, scale: 1.2, motion: .spring(duration: 2, bounce: 0.5)), 2),
        (Pose(x: 40, y: -10, scale: 0.9, degrees: 4, looksBack: true, motion: .spring(duration: 2, bounce: 0.5)), 2),
        (Pose(x: 10, motion: .spring(duration: 2, bounce: 0.5)), .infinity),
    ]
    var body: some View {
        let (pose, seconds) = step.map { Self.flight[$0] } ?? (Pose(), .infinity)
        BirdArtwork(bird, looksBack: pose.looksBack)
            .rotationEffect(turns: pose.degrees / 360).scaleEffect(pose.scale).offset(x: pose.x, y: pose.y).animation(pose.motion)
            .after(seconds.isFinite ? seconds : nil, id: step) { yard.hasArrived = true; step = (step ?? 0) + 1 }
    }
}

/// How much is left of something.
struct SupplyGauge: View {
    let yard: Backyard, supply: Supply
    var width: Float = 4
    var body: some View {
        let left = yard.rest(of: supply, at: World.shared.now)
        switch supply {
        case .food:
            Gauge("Food", value: left, in: 0...supply.whole * 3600) {
                Image(Art.photo("Bird Food-\(yard.food.name)")).scaledToFit().id(yard.food.name).transition(.scale(0.5).combined(with: .opacity))
            }
            .tint(Color(0xFF9F0A), Color(0xFF375F)).lineWidth(width)
        case .water:
            Gauge("Water", value: left, in: 0...supply.whole * 3600) { Image(.drop).symbolStyle(.symbol(width * 4).bold).foregroundStyle(Color(0x32ADE6)) }
                .tint(Color(0x64D2FF), Color(0x0A84FF)).lineWidth(width)
        }
    }
}
