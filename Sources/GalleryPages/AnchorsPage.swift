// GalleryPages/AnchorsPage.swift
// Panels that can be thrown into a corner, made of nothing but what every program has.

import Loom
import LoomFoundation
import LoomViews
import SIMDKit

/// Something that has its place at one of several anchors.
nonisolated protocol Anchored: Identifiable { var anchor: Alignment { get set } }

/// How things lie that are at the same anchor.
enum Spread: String, CaseIterable {
    case cascade = "Cascade", fan = "Fan", arch = "Arch", circle = "Circle"

    struct Pose { var offset = SIMD2<Float>.zero, turns = 0.0, scale = 1.0 }
    /// - Parameters:
    ///   - i: Which one it is of `n`. The last one is on top.
    ///   - inward: Where there is room.
    func pose(_ i: Int, of n: Int, inward: SIMD2<Float>) -> Pose {
        if n < 2 { return Pose() }
        let below = Float(n - 1 - i), middle = Float(i) - Float(n - 1) / 2, side: Float = inward.x == 0 ? 1 : inward.x, down: Float = inward.y == 0 ? 1 : inward.y
        switch self {
        case .cascade: return Pose(offset: SIMD2(side, down) * below * 14, scale: 1 - Double(below) * 0.04)
        case .fan: return Pose(turns: Double(middle * side) * 0.02)
        case .arch: return Pose(offset: SIMD2(middle * 34 + side * Float(n - 1) * 17, down * (18 - middle * middle * 5)), turns: Double(middle) * 0.018)
        case .circle:
            let r = 20 + Float(n) * 7, w = Maths.sineAndCosine(2 * .pi * Double(i) / Double(n))
            return Pose(offset: SIMD2(side, down) * r + SIMD2(Float(w.sine), -Float(w.cosine)) * r)
        }
    }
}

/// Views at the anchors of the room there is. They can be dragged and thrown from one to another, and those at the same one spread.
struct AnchorBoard<Item: Anchored, Content: View>: View {
    /// Those further on lie on top.
    @Binding var items: [Item]
    let anchors: [Alignment], spread: Spread
    let name: (Item) -> String, content: (Item) -> Content
    @State private var held: Item.ID?
    @State private var pull = SIMD2<Float>.zero

    private func drag(_ id: Item.ID, _ d: Drag, in room: GeometryProxy) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        if d.phase == .began { items.append(items.remove(at: i)) }
        if d.phase == .ended { items[i].anchor = room.nearest(to: d, from: items[i].anchor, among: anchors) }
        held = d.isOver ? nil : id
        pull = d.isOver ? .zero : d.translation
    }
    private func pose(of item: Item, in room: GeometryProxy) -> Spread.Pose {
        if held == item.id { return Spread.Pose(offset: pull, scale: 1.04) }
        let same = items.filter { $0.anchor == item.anchor && $0.id != held }, i = same.firstIndex { $0.id == item.id } ?? 0
        return spread.pose(i, of: same.count, inward: room.inward(from: item.anchor))
    }
    private func next(_ item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), let k = anchors.firstIndex(of: item.anchor) else { return }
        items[i].anchor = anchors[(k + 1) % anchors.count]
    }
    var body: some View {
        GeometryReader { room in
            ZStack {
                ForEach(items) { item in
                    let p = pose(of: item, in: room)
                    content(item)
                        .onDrag { drag(item.id, $0, in: room) }
                        .accessibilityLabel(name(item))
                        .accessibilityAction(named: "Move on") { next(item) }
                        .scaleEffect(p.scale).rotationEffect(turns: p.turns).offset(p.offset)
                        .animation(.snappy)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: item.anchor)
                }
            }
        }
    }
}

struct AnchorsPage: View {
    private nonisolated struct Card: Anchored { let id: Int; var anchor: Alignment, color: UInt32 }
    @State private var spread = Spread.cascade
    @State private var cards = [0x1B9FE8, 0xF7B21E, 0xE8408A, 0x17A398, 0x7A5CF0].enumerated().map { i, c in Card(id: i + 1, anchor: i < 3 ? .bottomTrailing : .topLeading, color: c) }
    var body: some View {
        VStack(spacing: 14) {
            Picker("Spread", selection: $spread, options: Spread.allCases) { $0.rawValue }.frame(width: 340)
            AnchorBoard(items: $cards, anchors: .everywhere, spread: spread, name: { "Card \($0.id)" }) { c in
                Text("\(c.id)").font(.title).frame(width: 110, height: 76).glass(Glass(Color(c.color), depth: 0.8, frost: 0.6, height: 9), radius: 20)
            }
        }
        .padding(20)
    }
}
