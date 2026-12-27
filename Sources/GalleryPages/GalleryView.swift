// GalleryPages/GalleryView.swift
// Everything there is, on a few pages, made of the same views that programs use.

import Loom
import LoomLight
public import LoomViews
import VectorSymbols

/// A page of the gallery.
public enum Page: String, CaseIterable, Sendable {
    case answers = "Answers", reading = "Reading", things = "Things", film = "Film", charts = "Charts", anchors = "Anchors", glass = "Glass", symbols = "Symbols", light = "Light", rows = "A million rows", languages = "Languages"
    var symbol: Symbol {
        switch self {
        case .answers: .bell; case .reading: .chat; case .things: .grid; case .film: .play; case .charts: .chart; case .anchors: .pin; case .glass: .circle; case .symbols: .star
        case .light: .sun; case .rows: .list; case .languages: .globe
        }
    }
    /// The page on its own.
    public var view: AnyView {
        switch self {
        case .answers: AnyView(AnswersPage())
        case .reading: AnyView(ReadingPage())
        case .things: AnyView(ThingsPage())
        case .film: AnyView(FilmPage())
        case .charts: AnyView(ChartsPage())
        case .anchors: AnyView(AnchorsPage())
        case .glass: AnyView(GlassPage())
        case .symbols: AnyView(SymbolsPage())
        case .light: AnyView(LightPage())
        case .rows: AnyView(RowsPage())
        case .languages: AnyView(LanguagesPage())
        }
    }
}

public struct GalleryView: View {
    @State private var page: Page? = .answers
    public init() {}
    public var body: some View {
        NavigationSplitView(selection: $page) {
            VStack(spacing: 2) { ForEach(Page.allCases, id: { $0 }) { p in SidebarItem(p.rawValue, symbol: p.symbol, value: p, selection: $page) } }
        } detail: { p in
            p.view
        }
    }
}

/// What all pages have around them.
struct Sheet<Content: View>: View {
    let title: String, says: String, content: Content
    init(_ title: String, _ says: String, @ViewBuilder content: () -> Content) { self.title = title; self.says = says; self.content = content() }
    var body: some View {
        ScrollView(title) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) { Text(title).font(.title); Text(says).secondary() }.padding(.horizontal, 4)
                content
            }
            .padding(20).frame(maxWidth: 760, alignment: .leading)
        }
    }
}
/// A light that isn't the one of the window, but only a picture.
struct LightPage: View {
    @State private var altitude = 8.0
    var body: some View {
        Sheet("Light", "The sky is a view like any other. A window is light, dark, or follows it.") {
            Sky(Daylight(sun: Sun(altitude: altitude, azimuth: altitude < 25 ? 250 : 170))).cornerRadius(20).frame(height: 260)
                .overlay(alignment: .bottomLeading) { Text("Sun at \(Int(altitude))°").monospacedDigit().padding(.horizontal, 12).padding(.vertical, 7).glass(.floating, radius: 15).padding(14) }
            Section("The hour") { Slider("Height of the sun", value: $altitude, in: -18...70) }
        }
    }
}
struct RowsPage: View {
    @State private var chosen: Int?
    var body: some View {
        List(0..<1_000_000, id: { $0 }, name: "Rows", rowHeight: 28) { i in
            HStack { Text("Row \(i + 1)").monospacedDigit().frame(width: 130, alignment: .leading); Text("\((i + 1) * 7919 % 100_003)").monospacedDigit().secondary(); Spacer() }
        }
    }
}
struct LanguagesPage: View {
    private let all = [
        "The quick brown fox jumps over the lazy dog.", "كل إنسان يولد حرا ومتساويا في الكرامة والحقوق.", "כל בני האדם נולדו בני חורין ושווים בערכם ובזכויותיהם.",
        "すべての人間は、生まれながらにして自由であり、かつ、尊厳と権利とについて平等である。", "सभी मनुष्यों को गौरव और अधिकारों के मामले में जन्मजात स्वतन्त्रता और समानता प्राप्त है।",
        "มนุษย์ทั้งหลายเกิดมามีอิสระและเสมอภาคกันในเกียรติศักดิ์และสิทธิ", "👩‍🚀 👨‍👩‍👧‍👦 🏳️‍🌈 🇮🇳",
    ]
    var body: some View {
        Sheet("Languages", "Every script, set by the same code, in every direction.") {
            Section { VStack(alignment: .leading, spacing: 14) { ForEach(all, id: { $0 }) { Text($0).font(TextLook(17)) } } }
        }
    }
}
struct SymbolsPage: View {
    @State private var chosen = Symbol.heart
    @State private var weight = 500.0
    @State private var times = 0
    var body: some View {
        Sheet("Symbols", "Drawn as lines, so that they can have any weight, turn into each other, and draw themselves.") {
            Section("One") {
                HStack(spacing: 24) {
                    Image(chosen, label: chosen.name).symbolStyle(.symbol(72).weight(Float(weight))).symbolReaction(.bounce, on: times)
                    VStack(alignment: .leading, spacing: 10) { Text(chosen.name).font(.heading); Slider("Weight", value: $weight, in: 200...900).frame(width: 240) }
                }
            }
            Section("All") {
                Grid(columnWidth: 44, spacing: 4) {
                    ForEach(Symbol.all, id: { $0.name }) { s in
                        Button(s.name, symbol: s) { chosen = s; times += 1 }.titles(false).buttonStyle(.borderless).symbolStyle(.symbol(22).weight(Float(weight)))
                    }
                }
            }
        }
    }
}
struct GlassPage: View {
    @State private var apart: Float = 4
    @State private var place = SIMD2<Float>(150, 40)
    @State private var before = SIMD2<Float>(0, 0)
    var body: some View {
        Sheet("Glass", "It runs together, mixes its colours, and frosts where it lies over something.") {
            Section("Drops of one liquid") {
                Slider("How far apart", value: $apart, in: -34...30)
                GlassGroup(spacing: 22) {
                    HStack(spacing: apart) {
                        ForEach([0x1B4FD8, 0xF7D21E, 0xE0567A, 0x17A398] as [UInt32], id: { $0 }) { c in
                            EmptyView().frame(width: 76, height: 76).glass(Glass(Color(c), depth: 0.9, frost: 0.8, height: 9), radius: 38).animation()
                        }
                    }
                }.padding(10)
            }
            // One over the other, light goes through all of them.
            ZStack {
                ForEach(0..<3) { i in
                    EmptyView().frame(width: 170, height: 110).glass(Glass(Color([0x1B9FE8, 0xF7D21E, 0xE8408A][i]), depth: 0.45, frost: 0.2, height: 9), radius: 26).offset(x: Float(i) * 90 - 90, y: Float(i) * 30 - 30)
                }
            }.frame(maxWidth: .infinity).frame(height: 190)
            ZStack(alignment: .topLeading) {
                Text("Glass takes its colour from what is behind it, and from the light of the hour. Where it lies over words, as it does here, two texts would be in each other's way. So it frosts by itself, the more the busier it is there, and what is written on it can be read. Drag it, to see that.").font(TextLook(17))
                Text("Read me anywhere").font(.heading).padding(.horizontal, 18).padding(.vertical, 16).glass(.floating, radius: 24).offset(x: place.x, y: place.y)
                    .onDrag { d in if d.phase == .began { before = place }; place = before + SIMD2(d.dx, d.dy) }
            }.frame(height: 170)
        }
    }
}
