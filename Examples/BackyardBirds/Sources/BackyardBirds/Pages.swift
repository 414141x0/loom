// The pages of the program.

import Foundation
import Loom
import LoomViews
import VectorSymbols

enum Place: String, CaseIterable, Codable {
    case backyards = "Backyards", birds = "Birds", plants = "Plants", account = "Account"
    var symbol: Symbol { switch self { case .backyards: .fountain; case .birds: .bird; case .plants: .leaf; case .account: .person } }
    @ViewBuilder var page: some View {
        switch self {
        case .backyards: BackyardsPage()
        case .birds: BirdsPage()
        case .plants: PlantsPage()
        case .account: AccountPage()
        }
    }
}

/// Places at the side where there is room for them, and in a bar where there isn't.
struct ContentView: View {
    @State private var place: Place? = .backyards
    @Environment({ $0.isNarrow }) private var isNarrow
    var body: some View {
        Group {
            if isNarrow {
                TabView {
                    Tab("Backyards", symbol: .fountain) { BackyardsPage() }
                    Tab("Birds", symbol: .bird) { BirdsPage() }
                    Tab("Plants", symbol: .leaf) { PlantsPage() }
                    Tab("Account", symbol: .person) { AccountPage() }
                }
            } else {
                NavigationSplitView(selection: $place) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Backyard Birds").font(.heading).padding(10)
                        ForEach(Place.allCases, id: { $0 }) { SidebarItem($0.rawValue, symbol: $0.symbol, value: $0, selection: $place) }
                    }
                } detail: { $0.page }
            }
        }
        // The clock is looked at once a minute: nothing here changes faster.
        .task { while (try? await Task.sleep(for: .seconds(60))) != nil { World.shared.now = .now } }
    }
}

/// A page under its name, with a field to look for something in it.
private struct Searchable<Content: View, Suggestions: View>: View {
    let title: String
    @Binding var text: String
    @ViewBuilder let suggestions: Suggestions
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView(title) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title)
                SearchField(text: $text)
                if text.isEmpty { ScrollView(.horizontal, "Suggestions") { HStack(spacing: 6) { suggestions } }.transition(.opacity) }
                content
            }
            .padding(20)
        }
    }
}
/// Something one may look for.
private struct Suggestion: View {
    let title: String, word: String
    @Binding var text: String
    var body: some View { Button(title) { text = word }.font(.caption) }
}

// MARK: - Backyards

struct BackyardsPage: View {
    @State private var search = ""
    var body: some View {
        let all = World.shared.backyards.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        NavigationStack {
            Searchable(title: "Backyards", text: $search) {
                ForEach(World.shared.backyards.filter { $0.visitor != nil }) { y in
                    Suggestion(title: "\(y.visitor!.species.name) in \(y.name)", word: y.name, text: $search)
                }
            } content: {
                GeometryReader { room in
                    let gap: Float = 10, columns = max(((room.width + gap) / (300 + gap)).rounded(.down), 1), width = ((room.width - gap * (columns - 1)) / columns).rounded(.down)
                    Grid(columnWidth: 300, spacing: gap) { ForEach(all) { BackyardCard(yard: $0, width: width) } }
                }
                if all.isEmpty { Text("No backyard is called “\(search)”.").secondary() }
            }
        }
    }
}

struct BackyardCard: View {
    let yard: Backyard, width: Float
    var body: some View {
        ZStack {
            // All of it leads there, but for the star.
            NavigationLink(yard.name) { BackyardPage(yard: yard) } label: { ZStack { Viewport(yard, width: width); state } }
            VStack { HStack { Spacer(); FavoriteButton(yard: yard) }; Spacer() }.padding(10)
        }
        .frame(width: width, height: Scenery(width: width).height)
    }
    private var state: some View {
        VStack {
            HStack { Text(yard.name).padding(.horizontal, 9).padding(.vertical, 6).glass(.floating, radius: .control); Spacer() }
            Spacer()
            HStack {
                ForEach(Supply.allCases, id: { $0 }) { s in
                    if s == .water { Spacer() }
                    SupplyGauge(yard: yard, supply: s, width: 3).frame(width: 34, height: 34).padding(5).glass(.floating, radius: 22)
                }
            }
        }
        .padding(10)
    }
}
struct FavoriteButton: View {
    let yard: Backyard
    var body: some View {
        Button("Favorite", symbol: yard.isFavorite ? .starFilled : .star) { yard.isFavorite.toggle() }.titles(false)
            .reaction(.bounce, on: yard.isFavorite).help(yard.isFavorite ? "Is a favorite" : "Make it a favorite")
    }
}

struct BackyardPage: View {
    let yard: Backyard
    @State private var showsAll = false
    var body: some View {
        ScrollView(yard.name) {
            VStack(alignment: .leading, spacing: 14) {
                HStack { Text(yard.name).font(.title); Spacer(); FavoriteButton(yard: yard) }
                GeometryReader { Viewport(yard, width: $0.width) }
                    .overlay(alignment: .bottom) { if let bird = yard.visitor { Happiness(yard: yard, bird: bird) } }
                Grid(columnWidth: 300, spacing: 10) { ForEach(Supply.allCases, id: { $0 }) { SupplyRow(yard: yard, supply: $0) } }
                Text("Recent Visitors").font(TextLook.body.bold.secondary).padding(.top, 8)
                Grid(columnWidth: 300, spacing: 10) {
                    ForEach(showsAll ? yard.past : Array(yard.past.prefix(6))) { v in
                        HStack(spacing: 12) {
                            BirdPortrait(bird: v.bird).frame(width: 60, height: 60)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.bird.species.name)
                                Text(span(World.shared.now.timeIntervalSince(v.start)) + " ago").secondary()
                            }
                            Spacer()
                        }
                        .padding(12).glass(radius: 20).transition(.opacity)
                    }
                }
                Button(showsAll ? "Show Less" : "Show More") { showsAll.toggle() }
            }
            .padding(20)
        }
    }
}

/// Says how a bird liked its food, for a while after it got some.
private struct Happiness: View {
    let yard: Backyard, bird: Bird
    private enum Step { case nothing, heart, words }
    @State private var step = Step.nothing
    @State private var seen: Date?
    var body: some View {
        let given = yard.refills[.food]
        HStack(spacing: 8) {
            if step != .nothing {
                Image(.heartFilled).symbolStyle(.symbol(22)).foregroundStyle(Color(0xFF2D55)).padding(8).transition(.scale(0.25).combined(with: .opacity))
                if step == .words { Text(bird.opinion(of: yard.food)).padding(.trailing, 16).transition(.opacity) }
            }
        }
        .glass(step == .nothing ? Glass(depth: 0, frost: 0, height: 0) : .floating, radius: 24).padding(12).animation(.bouncy)
        .task(id: given) {
            guard let before = seen, before != given else { seen = given; return }
            seen = given
            for (next, seconds) in [(Step.heart, 1.0), (.words, 4), (.heart, 1)] {
                step = next
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            }
            step = .nothing
        }
    }
}

private struct SupplyRow: View {
    let yard: Backyard, supply: Supply
    @State private var chooses = false
    @Environment({ $0.isNarrow }) private var isNarrow
    var body: some View {
        Button(supply == .food ? "Choose Food" : "Refill Water", action: { if supply == .food { chooses = true } else { World.shared.refillWater(yard) } }) {
            HStack(spacing: 12) {
                SupplyGauge(yard: yard, supply: supply, width: 5).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(supply == .food ? yard.food.name : "Water")
                    Text(span(yard.rest(of: supply, at: World.shared.now)) + " remaining").secondary().rolling()
                }
                Spacer()
                Image(supply == .food ? .swap : .refresh).foregroundStyle(Color(0x8E8E93))
            }
            .padding(12).glass(radius: 20)
        }
        .buttonStyle(.bare)
        .sheet("Bird Food", isPresented: $chooses, height: .part(0.85)) { FoodSheet(yard: yard, isShown: $chooses).frame(width: isNarrow ? nil : 480, height: isNarrow ? nil : 520) }
    }
}

// MARK: - Food

private let gold = Color(0xD09E12)

private struct FoodSheet: View {
    let yard: Backyard
    @Binding var isShown: Bool
    private func shelf(_ title: String, _ all: [Food]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(TextLook.body.bold.secondary)
            ScrollView(.horizontal, title) { HStack(spacing: 10) { ForEach(all) { FoodCard(yard: yard, food: $0, isShown: $isShown) } }.padding(.bottom, 4) }
        }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack { Text("Bird Food").font(.title); Spacer(); Button("Done") { isShown = false }.buttonStyle(.prominent) }
                    NavigationLink("Bird Food Shop", symbol: .house) { Shop() }
                    shelf("Premium", Food.special)
                    shelf("Standard", Food.standard)
                }
            }
        }
    }
}
private struct FoodCard: View {
    let yard: Backyard, food: Food
    @Binding var isShown: Bool
    var body: some View {
        let n = World.shared.count(of: food), isMissing = food.isSpecial && n == 0
        VStack(spacing: 8) {
            Image(Art.photo("Bird Food-\(food.name)")).scaledToFit().frame(width: 72, height: 72).padding(12)
                .overlay(alignment: .bottomTrailing) {
                    if food.isSpecial { Text("\(n)").font(TextLook.caption.bold.color(.white)).padding(.horizontal, 7).padding(.vertical, 3).background(gold, radius: 9) }
                }
            Text(food.name).bold()
            Text(food.summary).font(TextLook.caption.secondary.aligned(.center).lines(2)).frame(height: 30)
            // What isn't there can't be given. The shop is one line higher.
            Button(food == yard.food && !isMissing ? "Refill" : "Choose") { World.shared.feed(yard, food); isShown = false }
                .buttonStyle(.prominent).disabled(isMissing).accessibilityLabel("Choose \(food.name)").help(isMissing ? "There is none left. The shop has more." : food.name)
        }
        .padding(12).frame(width: 190).glass(radius: 20)
    }
}
private struct Shop: View {
    var body: some View {
        ScrollView("Bird Food Shop") { shelves }
    }
    private var shelves: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Bird Food Shop").font(.title)
            Text("This is a sample: nothing is paid.").font(TextLook.caption.secondary)
            ForEach(Food.special) { f in
                Section(f.name) {
                    ForEach(f.packs) { p in
                        HStack(spacing: 12) {
                            Image(Art.photo(p.count > 1 ? "Bird Food-Shop Alternates-\(f.name)" : "Bird Food-\(f.name)")).scaledToFit().frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 2) { Text(p.name).bold(); Text(p.summary).font(TextLook.caption.secondary) }
                            Spacer()
                            Button(p.price) { World.shared.buy(p, of: f) }.accessibilityLabel("Buy \(p.name) for \(p.price)")
                        }
                    }
                    Text("You have \(World.shared.count(of: f))").font(TextLook.caption.secondary).rolling()
                }
            }
        }
    }
}

// MARK: - Birds and plants

struct BirdsPage: View {
    @State private var search = ""
    var body: some View {
        Searchable(title: "Birds", text: $search) {
            ForEach(Species.allCases, id: { $0 }) { Suggestion(title: $0.name, word: $0.name, text: $search) }
        } content: {
            Grid(columnWidth: 110, spacing: 20) {
                ForEach(World.shared.birds.filter { search.isEmpty || $0.species.name.localizedCaseInsensitiveContains(search) }) { b in
                    VStack(spacing: 6) {
                        BirdPortrait(bird: b, inset: 10).frame(width: 90, height: 90)
                        Text(b.species.name)
                        Text(b.lastVisit.map { "Seen \(span(World.shared.now.timeIntervalSince($0))) ago" } ?? "Not yet seen").font(TextLook.caption.secondary)
                    }
                    .help(b.species.summary)
                }
            }
        }
    }
}

struct PlantsPage: View {
    @State private var search = ""
    var body: some View {
        let t = Color(0x8E8E93)
        Searchable(title: "Plants", text: $search) {
            ForEach(PlantSpecies.allCases, id: { $0 }) { Suggestion(title: $0.name, word: $0.name, text: $search) }
        } content: {
            Grid(columnWidth: 110, spacing: 20) {
                ForEach(World.shared.plants.filter { search.isEmpty || $0.species.name.localizedCaseInsensitiveContains(search) }) { p in
                    VStack(spacing: 6) {
                        // The pot stands a little below the edge of its frame.
                        ZStack { PlantArtwork(p).frame(width: 90, height: 90).offset(y: 6) }.frame(width: 90, height: 90).background(t.opacity(0.18)).cornerRadius(45)
                        Text(p.species.name)
                    }
                }
            }
        }
    }
}

// MARK: - Account

struct AccountPage: View {
    @State private var isEditing = false
    @State private var isShopping = false
    @Environment({ $0.isNarrow }) private var isNarrow
    var body: some View {
        let world = World.shared
        Form {
            HStack { Text("Account").font(.title); Spacer(); Button("Edit Account", symbol: .pencil) { isEditing = true } }
            VStack(spacing: 6) {
                BirdPortrait(bird: world.birds[0]).frame(width: 80, height: 80)
                HStack(spacing: 5) {
                    Image(.bird).symbolStyle(.symbol(17).bold).foregroundStyle(world.pass == .premium ? gold : Color(0x5E5CE6))
                    Text(world.name).font(.heading)
                }
                Text(world.joined).font(TextLook.caption.secondary)
            }
            .frame(maxWidth: .infinity)
            Section {
                if world.pass != .premium { Text(world.pass == nil ? "More birdhouses and feeders with unlimited backyards for happy habitats" : "Unlock the complete backyard experience with early access to new bird species and more!") }
                Button(world.pass == nil ? "Get Backyard Birds Pass" : "Your Backyard Birds Pass: \(world.pass!.rawValue)", symbol: .cart) { isShopping = true }
            }
        }
        .sheet("Account Information", isPresented: $isEditing) { AccountForm(isShown: $isEditing).frame(width: isNarrow ? nil : 340) }
        .sheet("Backyard Birds Pass", isPresented: $isShopping) { PassShop(isShown: $isShopping).frame(width: isNarrow ? nil : 340) }
    }
}
private struct AccountForm: View {
    @Binding var isShown: Bool
    @State private var name = World.shared.name
    @State private var email = World.shared.email
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Account Information").font(.title)
            LabeledContent("Name") { TextField("Display Name", text: $name).textContentType(.name).textInputAutocapitalization(.words).frame(width: 200) }
            LabeledContent("Email") { TextField("Email Address", text: $email).textContentType(.emailAddress).textInputAutocapitalization(.never).frame(width: 200) }
            HStack {
                Spacer()
                Button("Cancel") { isShown = false }
                Button("Done") { World.shared.name = name; World.shared.email = email; isShown = false }.buttonStyle(.prominent).disabled(name.isEmpty)
            }
        }
    }
}
private struct PassShop: View {
    @Binding var isShown: Bool
    @State private var chosen = World.shared.pass ?? .premium
    var body: some View {
        let evening = Light(at: 20.75)
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                BirdArtwork(World.shared.birds[1], looksBack: true).frame(width: 100, height: 100)
                Text("Backyard Birds Pass").font(TextLook.title.color(.white))
            }
            .padding(18).frame(maxWidth: .infinity).background(evening.top.color.multiplied(by: Color(0xB8A8E0)), evening.bottom.color.multiplied(by: Color(0xD8A0B8)), radius: .card)
            ForEach(Pass.allCases, id: { $0 }) { p in
                Button(p.rawValue, action: { chosen = p }) {
                    HStack {
                        Image(chosen == p ? .checkCircle : .circle)
                        VStack(alignment: .leading, spacing: 2) { Text(p.rawValue).bold(); Text(p.summary).font(TextLook.caption.secondary) }
                        Spacer()
                        Text(p.price).monospacedDigit()
                    }
                    .padding(10).glass(radius: .card)
                }
                .buttonStyle(.bare)
            }
            Text("This is a sample: nothing is paid.").font(TextLook.caption.secondary)
            HStack { Button("Not Now") { isShown = false }; Button("Subscribe") { World.shared.pass = chosen; isShown = false }.buttonStyle(.prominent) }
        }
    }
}
