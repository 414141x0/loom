// What there is in the world: kinds of birds, plants and food, and the colours they come in.

import Loom

/// A colour as painters of birds think of it.
struct Tone: Hashable {
    var hue: Double, saturation: Double, brightness: Double
    /// - Parameter degrees: On the circle of colours.
    init(_ degrees: Double, _ saturation: Double, _ brightness: Double) { hue = degrees / 360; self.saturation = saturation; self.brightness = brightness }
    var color: Color { Color(hue: Float(hue), saturation: Float(saturation), brightness: Float(brightness)) }
    /// On the way to another one, around the circle where that is shorter.
    func blended(with t: Tone, _ share: Double) -> Tone {
        let way = (t.hue - hue).truncatingRemainder(dividingBy: 1), short = (2 * way).truncatingRemainder(dividingBy: 1) - way
        var h = (hue + short * share).truncatingRemainder(dividingBy: 1)
        if h < 0 { h += 1 }
        return Tone(h * 360, saturation + (t.saturation - saturation) * share, brightness + (t.brightness - brightness) * share)
    }

    static let white = Tone(0, 0, 1)
    static let beige = Tone(28, 0.17, 0.94), ink = Tone(285, 0, 0.29), blue = Tone(212, 0.43, 0.85), brown = Tone(28, 0.70, 0.54)
    static let darkBlue = Tone(212, 0.64, 0.80), green = Tone(89, 0.53, 0.77), lightGreen = Tone(90, 0.13, 0.95), lightPurple = Tone(283, 0.37, 0.90)
    static let orange = Tone(30, 0.81, 0.94), pink = Tone(327, 0.48, 0.91), purple = Tone(283, 0.61, 0.86), red = Tone(353, 0.75, 0.87)
    static let teal = Tone(166, 0.64, 0.77), chalk = Tone(0, 0, 0.96), yellow = Tone(37, 0.68, 0.94)
}

/// The colours of one bird.
struct Plumage: Hashable {
    var body: Tone, wing: Tone, beak: Tone, belly: Tone, accent: Tone
    init(_ body: Tone, wing: Tone? = nil, beak: Tone = .ink, belly: Tone = .white, accent: Tone = .white) {
        self.body = body; self.wing = wing ?? body; self.beak = beak; self.belly = belly; self.accent = accent
    }
}

enum Species: Int, CaseIterable, CustomStringConvertible {
    case swallow = 1, dove, chickadee, petrel, cardinal, hummingbird
    var description: String { ["swallow", "dove", "chickadee", "petrel", "cardinal", "hummingbird"][rawValue - 1] }
    var name: String { description.prefix(1).uppercased() + description.dropFirst() }
    var summary: String {
        switch self {
        case .swallow: "A cutie, common to many a backyard."
        case .dove: "Happy to eat just about anything."
        case .chickadee: "Particularly picky about its food."
        case .petrel: "Enjoys a good backyard fountain."
        case .cardinal: "Loud and proud, with amazing style."
        case .hummingbird: "Frequent flier amongst the flowers."
        }
    }
    /// How large it is next to the others.
    var scale: Float { switch self { case .swallow: 0.83; case .chickadee: 0.71; case .hummingbird: 0.76; default: 1 } }
    /// Only members see it so early.
    var isEarly: Bool { self == .chickadee }

    /// A sheet of the drawing, and what is painted with. They lie on each other in this order.
    typealias Part = (name: String, tone: (Plumage) -> Tone)
    var parts: [Part] {
        let feet: Part = ("Feet", { _ in .white }), body: Part = ("Body", { $0.body }), belly: Part = ("Belly", { $0.belly }), chin: Part = ("Chin", { $0.accent })
        let eye: Part = ("Eye", { _ in .white }), beak: Part = ("Beak", { $0.beak }), wing: Part = ("Wing", { $0.wing })
        return switch self {
        case .swallow: [feet, body, belly, chin, eye, beak, wing]
        case .dove: [feet, body, belly, eye, wing, beak]
        case .chickadee: [feet, body, belly, eye, beak, wing]
        case .petrel: [feet, body, belly, chin, ("Head", { _ in .ink }), eye, beak, wing]
        case .cardinal: [feet, body, belly, beak, eye, wing]
        case .hummingbird: [("BackWing1", { $0.wing }), body, belly, chin, eye, beak, ("FrontWing1", { $0.wing })]
        }
    }
    var plumages: [Plumage] {
        switch self {
        case .swallow:
            [Plumage(.red), Plumage(.brown, belly: .beige, accent: .orange), Plumage(.orange, accent: .ink), Plumage(.darkBlue, accent: .ink), Plumage(.ink, accent: .red), Plumage(.chalk, accent: .blue), Plumage(.purple, accent: .ink)]
        case .dove:
            [Plumage(.red, beak: .yellow), Plumage(.brown, belly: .beige), Plumage(.yellow), Plumage(.blue, wing: .chalk), Plumage(.ink, belly: .ink), Plumage(.chalk, belly: .chalk), Plumage(.purple, belly: .lightPurple)]
        case .chickadee:
            [Plumage(.red, beak: .yellow), Plumage(.brown, beak: .yellow), Plumage(.yellow, beak: .yellow), Plumage(.blue, wing: .ink, beak: .yellow), Plumage(.ink), Plumage(.chalk, beak: .yellow), Plumage(.purple, belly: .lightPurple)]
        case .petrel:
            [
                Plumage(.red, beak: .yellow, belly: .chalk, accent: .chalk), Plumage(.brown, beak: .yellow, belly: .beige, accent: .orange), Plumage(.yellow, beak: .yellow, accent: .orange),
                Plumage(.blue, beak: .yellow, accent: .blue), Plumage(.ink, beak: .yellow, accent: .ink), Plumage(.chalk, beak: .yellow, accent: .chalk), Plumage(.purple, belly: .lightPurple, accent: .purple),
            ]
        case .cardinal:
            [Plumage(.red, beak: .yellow, belly: .beige), Plumage(.brown, beak: .yellow, belly: .beige), Plumage(.yellow, beak: .brown), Plumage(.blue), Plumage(.ink, belly: .red), Plumage(.chalk), Plumage(.purple, belly: .lightPurple)]
        case .hummingbird:
            [
                Plumage(.green, belly: .lightGreen, accent: .pink), Plumage(.darkBlue, accent: .pink), Plumage(.yellow, accent: .pink), Plumage(.ink, accent: .purple),
                Plumage(.purple, belly: .lightPurple, accent: .purple), Plumage(.teal, belly: .lightGreen, accent: .darkBlue),
            ]
        }
    }
}

enum PlantSpecies: Int, CaseIterable {
    case foxglove = 1, snakePlant, colocasia, kentiaPalm, alocasia
    var name: String { switch self { case .foxglove: "Foxglove"; case .snakePlant: "Snake Plant"; case .colocasia: "Colocasia"; case .kentiaPalm: "Kentia Palm"; case .alocasia: "Alocasia" } }
    /// Whether the pot is behind the plant.
    var potIsBehind: Bool { self == .foxglove }
}

/// Something to eat. What is special has to be bought.
struct Food: Identifiable, Hashable {
    /// How it is sold.
    struct Pack: Identifiable, Hashable { let name: String, summary: String, price: String, count: Int; var id: String { name } }
    let name: String, summary: String
    var packs: [Pack] = []
    var id: String { name }
    var isSpecial: Bool { !packs.isEmpty }

    /// In the order of their names.
    static let all = [
        Food(name: "Corn", summary: "Sweet treats for our feathered friends."),
        Food(name: "Golden Acorn", summary: "Birds crave this golden treat.", packs: [
            Pack(name: "Golden Acorn", summary: "An acorn for birds to eat.", price: "$0.99", count: 1),
            Pack(name: "Pile of Golden Acorns", summary: "Acorns for birds to eat.", price: "$1.99", count: 5),
        ]),
        Food(name: "Millet Seeds", summary: "Fun fall flavor in every bite."),
        Food(name: "Nectar", summary: "A sweet nectar to draw birds to your backyard.", packs: [
            Pack(name: "Cup of Nectar", summary: "A sweet nectar that attracts birds.", price: "$0.99", count: 1),
            Pack(name: "Bottle of Nectar", summary: "A whole bottle of sweet nectar.", price: "$1.99", count: 5),
        ]),
        Food(name: "Nutrition Pellet", summary: "A nutritious snack that any bird loves.", packs: [
            Pack(name: "Nutritional Pellet", summary: "A nutritious snack that any bird loves.", price: "$1.99", count: 1),
            Pack(name: "Box of Nutrition Pellets", summary: "Plenty of pellets for bird visitors.", price: "$3.99", count: 5),
        ]),
        Food(name: "Peanuts", summary: "Deshelled peanuts, buttery smooth taste!"),
        Food(name: "Safflower Seeds", summary: "The bitter rival of sunflower seeds."),
        Food(name: "Sorghum Seeds", summary: "Winter delight to make for a cozy backyard."),
        Food(name: "Sunflower Seeds", summary: "A favorite for many backyard visitors."),
    ]
    static let special = ["Nutrition Pellet", "Nectar", "Golden Acorn"].compactMap { n in all.first { $0.name == n } }
    static let standard = all.filter { !$0.isSpecial }
}
