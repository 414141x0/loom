// The backyards, who has been there, and what somebody does for them. All of it is in memory, and made anew each time.

import Foundation
import Loom
import LoomViews

/// The same numbers each time, those of `drand48`, so that everybody gets the backyards that this sample is known for.
struct Dice: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt32) { state = UInt64(seed) << 16 | 0x330E }
    private mutating func share() -> Double { state = (state &* 0x5_DEEC_E66D &+ 0xB) & 0xFFFF_FFFF_FFFF; return Double(state) * 0x1p-48 }
    mutating func next() -> UInt64 { UInt64(share() * 0x1p64) ^ UInt64(share() * 0x1p16) }
}

final class Bird: Identifiable {
    let id: Int, species: Species, plumage: Plumage
    /// What it likes best, and what it doesn't.
    let favorite: Food, disliked: [Food]
    /// The time of day in its portrait, in hours.
    let hour: Double
    var lastVisit: Date?
    init(id: Int, _ s: Species, _ p: Plumage, favorite: Food, disliked: [Food] = [], hour: Double) {
        self.id = id; species = s; plumage = p; self.favorite = favorite; self.disliked = disliked; self.hour = hour
    }
    nonisolated deinit {}
    /// What it thinks of something it was given.
    func opinion(of f: Food) -> String {
        if f.isSpecial { return "The \(species) enjoyed the \(f.name)!" }
        if f == favorite { return "The \(species) loved the \(f.name)!" }
        return disliked.contains(f) ? "The \(species) did not like the \(f.name)…" : "The \(species) had no opinion on the \(f.name)."
    }
}
struct Plant: Identifiable, Hashable { let id: Int, species: PlantSpecies, variant: Int }
struct Visit: Identifiable { let id: Int, bird: Bird, start: Date; var isNow: Bool }

enum Supply: CaseIterable {
    case food, water
    /// Hours until there is little left, and until there is nothing.
    var low: Double { self == .food ? 8 : 15 }
    var whole: Double { low + 1 }
}

final class Backyard: Identifiable {
    let id: Int, name: String
    /// What time it was there when the program was started, in hours.
    let hour: Double
    let leading: [Plant], trailing: [Plant]
    let floor: Int, fountain: Int, leadingSilhouette: Int, trailingSilhouette: Int
    @Shared(undoable: true) var isFavorite = false
    @Shared var food: Food
    @Shared var refills: [Supply: Date]
    @Shared var visits: [Visit] = []
    /// Whether the bird that is there now has been seen coming.
    @Shared var hasArrived = true

    init(id: Int, name: String, hour: Double, food: Food, leading: [Plant], trailing: [Plant], refills: [Supply: Date], _ random: inout Dice) {
        self.id = id; self.name = name; self.hour = hour; self.leading = leading; self.trailing = trailing
        floor = .random(in: 0..<4, using: &random); fountain = .random(in: 0..<3, using: &random)
        leadingSilhouette = .random(in: 0..<10, using: &random); trailingSilhouette = .random(in: 0..<10, using: &random)
        _food = Shared(wrappedValue: food, undoable: true); _refills = Shared(wrappedValue: refills, undoable: true)
    }
    nonisolated deinit {}
    var visitor: Bird? { visits.first { $0.isNow }?.bird }
    var past: [Visit] { visits.filter { !$0.isNow }.sorted { $0.start > $1.start } }
    /// How many seconds something lasts.
    func rest(of s: Supply, at now: Date) -> Double { max((refills[s] ?? now).addingTimeInterval(s.whole * 3600).timeIntervalSince(now), 0) }
}

/// Everything there is.
final class World {
    static let shared = World()
    let backyards: [Backyard], birds: [Bird], plants: [Plant]
    /// What time it is. It is looked at once a minute.
    @Shared var now = Date.now
    /// How much there is of what had to be bought.
    @Shared(undoable: true) var owned = ["Nutrition Pellet": 3]
    @Shared(undoable: true) var name = "Ravi Patel"
    @Shared(undoable: true) var email = "ravipatel@icloud.com"
    @Shared var pass: Pass?
    let joined = "Joined June 05, 2023"
    let start = Date.now
    /// Hours since the program was started.
    var elapsed: Double { now.timeIntervalSince(start) / 3600 }

    private init() {
        // Birds
        var random = Dice(1), birds: [Bird] = [], plants: [Plant] = []
        let foods = Food.all, start = start
        func add(_ s: Species, _ p: Plumage? = nil) {
            let favorite = foods.randomElement(using: &random)!
            if let p { return birds.append(Bird(id: birds.count, s, p, favorite: favorite, hour: 12)) }
            let n = Int.random(in: 0..<3, using: &random)
            var left = foods.filter { $0 != favorite }, disliked: [Food] = []
            for _ in 0..<n { let f = left.randomElement(using: &random)!; disliked.append(f); left.removeAll { $0 == f } }
            let p = s.plumages.randomElement(using: &random)!
            birds.append(Bird(id: birds.count, s, p, favorite: favorite, disliked: disliked, hour: .random(in: 0..<86_400, using: &random) / 3600))
        }
        add(.hummingbird, Species.hummingbird.plumages[0]); add(.hummingbird, Species.hummingbird.plumages[2])
        for s in Species.allCases { add(s) }
        for s in Species.allCases { for _ in 0..<Int.random(in: 5..<8, using: &random) { add(s) } }

        // Plants
        func plant(_ s: PlantSpecies, _ random: inout Dice) -> Plant {
            plants.append(Plant(id: plants.count, species: s, variant: .random(in: 0..<4, using: &random)))
            return plants.last!
        }
        random = Dice(1)
        for s in PlantSpecies.allCases { for _ in 0..<Int.random(in: 1...3, using: &random) { _ = plant(s, &random) } }

        // Backyards
        random = Dice(8)
        func three(_ random: inout Dice) -> [Plant] { (0..<3).map { _ in plant(PlantSpecies.allCases.randomElement(using: &random)!, &random) } }
        func ago(_ hours: Double) -> Date { start.addingTimeInterval(-hours * 3600) }
        func full(_ name: String, _ hour: Double, _ random: inout Dice) -> Backyard {
            let food = foods.randomElement(using: &random)!, a = three(&random), b = three(&random)
            let water = Double.random(in: 0.25..<0.75, using: &random), eaten = Double.random(in: 0.25..<0.75, using: &random)
            return Backyard(id: 0, name: name, hour: hour, food: food, leading: a, trailing: b, refills: [.water: ago(15 * water), .food: ago(8 * eaten)], &random)
        }
        let a = three(&random), b = three(&random)
        var all = [Backyard(id: 1, name: "Bird Springs", hour: 8, food: foods.last!, leading: a, trailing: b, refills: [.water: ago(9), .food: ago(8 * 0.33)], &random)]
        all[0].isFavorite = true
        for (name, hour) in [("Feathered Friends", 12.0), ("Calm Palms", 20), ("Chirp Center", 21), ("Quiet Haven", 6)] { all.append(full(name, hour, &random)) }

        // Who was there, and who is
        random = Dice(1)
        var visits = 0
        let guests = birds.shuffled(using: &random).filter { !$0.species.isEarly }
        for minutes in stride(from: 5, through: 300, by: 40) {
            for (y, bird) in zip(all, guests.shuffled(using: &random)) {
                let at = ago(Double(minutes) / 60)
                _ = Double.random(in: 5...30, using: &random)
                visits += 1
                y.visits.append(Visit(id: visits, bird: bird, start: at, isNow: false))
                bird.lastVisit = max(bird.lastVisit ?? .distantPast, at)
            }
        }
        random = Dice(4)
        let known = birds.filter { !$0.species.isEarly }, first = birds.first { $0.species == .hummingbird }!
        for (y, bird) in zip(all, known.shuffled(using: &random)) {
            visits += 1
            y.visits.append(Visit(id: visits, bird: y === all[0] ? first : bird, start: start, isNow: true))
            // One bird is only just coming.
            y.hasArrived = y !== all[0]
        }
        self.birds = birds; self.plants = plants; backyards = all
    }
    nonisolated deinit {}

    func count(of f: Food) -> Int { owned[f.name] ?? 0 }
    /// Puts food into a backyard. Returns whether there was any.
    func feed(_ y: Backyard, _ f: Food) {
        if f.isSpecial { owned[f.name] = max(count(of: f) - 1, 0) }
        y.food = f
        y.refills[.food] = .now
        now = .now
    }
    func refillWater(_ y: Backyard) { y.refills[.water] = .now; now = .now }
    /// Nothing is paid here. It is only a sample.
    func buy(_ p: Food.Pack, of f: Food) { owned[f.name] = count(of: f) + p.count }
}

enum Pass: String, CaseIterable {
    case individual = "Individual", family = "Family", premium = "Premium"
    var summary: String { switch self { case .individual: "Unlimited backyards and more decorations"; case .family: "Share your pass with up to 6 accounts"; case .premium: "The full backyard experience" } }
    var price: String { switch self { case .individual: "$4.99"; case .family: "$7.99"; case .premium: "$11.99" } }
}

/// How long something is, or how long ago, in one unit.
func span(_ seconds: Double) -> String { seconds >= 3600 ? "\(Int(seconds / 3600)) hr" : seconds >= 60 ? "\(Int(seconds / 60)) min" : "\(Int(seconds)) sec" }
