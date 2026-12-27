// GalleryPages/ThingsPage.swift
// Things that are pushed, put in order and looked up.

import Loom
import LoomFoundation
import LoomViews

struct Place: Identifiable, Equatable { let id: Int, name: String, color: Color, people: Int, height: Int }
let places = [
    Place(id: 1, name: "Bergen", color: Color(0x2F6FED), people: 291_940, height: 12), Place(id: 2, name: "Oaxaca", color: Color(0xF47230), people: 264_251, height: 1555),
    Place(id: 3, name: "Kyoto", color: Color(0xE8408A), people: 1_463_723, height: 50), Place(id: 4, name: "Leh", color: Color(0x17A398), people: 30_870, height: 3500),
    Place(id: 5, name: "Porto", color: Color(0xF2B233), people: 231_800, height: 83),
]

struct ThingsPage: View {
    @State private var order = places
    @State private var current = 1
    @State private var search = ""
    @State private var tags = ["sea", "old town"]
    @State private var chosen: Set<Int> = [2]
    @State private var open: Place?
    @State private var rows = places
    @Environment({ $0.locale }) private var locale

    var body: some View {
        ZStack(alignment: .topLeading) {
            Sheet("Things", "To push along, put in order, and find again.") {
                Carousel(places, current: $current, share: 0.6) { p in Card(place: p).padding(6) }.frame(height: 170)
                HStack { Spacer(); PageControl(count: places.count, current: $current); Spacer() }
                HStack {
                    AvatarStack(places) { p in
                        Text(String(p.name.prefix(1))).foregroundStyle(.white).fontWeight(600).frame(width: 34, height: 34).glass(.tinted(p.color), radius: 17)
                    }
                    Spacer()
                    PathControl(["World", "Europe", "Norway"]) { _ in }
                }
                Section("In your order") { ReorderableStack($order) { p in RowOf(place: p) } }
                Section("Push to the side") {
                    ForEach(rows) { p in
                        RowOf(place: p).swipeActions { Button("Delete", symbol: .trash, role: .destructive) { rows.removeAll { $0.id == p.id } }.titles(false) }
                            .animation(Animation.smooth.delay(0.1)).transition(.opacity)
                    }
                }
                Section("Find") {
                    SearchField(text: $search)
                    TokenField("Add a tag", tokens: $tags)
                    Table("Places", rows: places.filter { locale.finds(search, in: $0.name) }, selection: $chosen, columns: [
                        TableColumn("Name", isAlphabetical: true) { $0.name },
                        TableColumn("People", isNumber: true, isBefore: { $0.people < $1.people }) { locale.text($0.people) },
                        TableColumn("Height", width: 110, isNumber: true, isBefore: { $0.height < $1.height }) { "\($0.height) m" },
                    ]).frame(height: 190)
                }
                Section("Of different heights") {
                    Lanes(columnWidth: 180, spacing: 10) {
                        ForEach(places) { p in Card(place: p).frame(height: Float(70 + p.id * 53 % 90)) }
                    }
                }
                Section("Opens into a page") {
                    Grid(columnWidth: 150, spacing: 10) {
                        ForEach(places) { p in
                            Button(p.name, action: { open = p }) { Card(place: p).frame(height: 96) }.buttonStyle(.bare).matched("card \(p.id)")
                        }
                    }
                }
            }
            if let p = open {
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Text(p.name).font(.title); Spacer(); Button("Close", symbol: .cross) { open = nil }.titles(false) }
                    Text("\(locale.text(p.people)) people, \(locale.text(p.height, .unit(.meter))) above the sea.")
                    Spacer()
                }
                .padding(24).glass(Glass(p.color, depth: 0.5, frost: 1), radius: 24).matched("card \(p.id)").transition(.zoom)
            }
        }
    }
}
private struct Card: View {
    let place: Place
    var body: some View {
        VStack(alignment: .leading) { Text(place.name).font(.heading); Spacer(); Text("\(place.height) m").secondary() }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).glass(place.color, radius: 20)
    }
}
private struct RowOf: View {
    let place: Place
    var body: some View {
        HStack(spacing: 10) { Image(.menu); Text(place.name); Spacer(); Text(place.people).monospacedDigit().secondary() }.padding(.horizontal, 12).padding(.vertical, 9).glass(radius: 14)
    }
}
