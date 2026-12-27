// Loom/Atlas.swift
// Pictures of glyphs, symbols, photos and drawings, on pages that the GPU keeps.

import FontCore
import FontDrawing
import FontGraphics
import FontLayout
import LoomFoundation
import LoomLayout

/// Keeps pictures of everything that isn't a box or glass.
struct Atlas: ~Copyable {
    /// Coloured glyphs have the first pages, photos and drawings those after them.
    static let glyphPages = 8, pictureSize: Float = 2046

    var glyphs: GlyphCache
    var pictures = ImageAtlas(width: 2048, height: 2048, channels: 4, maximumPages: 4)
    /// Photos in the sizes in which they were needed. Each step is smaller than the one before by the square root of 2.
    private var photos: [PhotoSize: ImageAtlas.Handle] = [:]
    private struct PhotoSize: Hashable { var photo: ObjectIdentifier, step: Int }
    /// Whether something had no room any more.
    var isFull = false

    init() {
        var o = GlyphCacheOptions()
        o.distancesAbove = 64; o.pageSize = 2048; o.maximumPages = Self.glyphPages
        glyphs = GlyphCache(o)
    }
    /// Lets go of what wasn't used since this was called last.
    mutating func forgetUnused() { glyphs.nextFrame(); pictures.nextFrame() }

    /// Adds the glyphs of a text to a list. Returns whether some of it was too far away.
    mutating func write(
        _ layout: TextLayout, at p: SIMD2<Int32>, _ color: Color, space: Int, scale: Float, into list: inout [Instance.Record], ink: ((Int) -> Color)? = nil
    ) -> Bool {
        let limit = Float(DisplayList.reach)
        var isPartial = false, color = color
        let isDone = glyphs.forEachSprite(of: layout, at: LayoutPoint(x: Double(p.x), y: Double(p.y)), scale: scale, color: { tag in
            if let ink { color = ink(tag) }
            return color.components
        }) { s in
            let f = s.frame
            if f.minX > limit || f.minY > limit || f.minX + f.width < -limit || f.minY + f.height < -limit { isPartial = true; return }
            list.append(Instance(s, color, space: space).record)
        }
        if !isDone { isFull = true }
        return isPartial
    }

    mutating func picture(_ s: Picture, _ color: Color, in frame: Rect2D) -> Sprite? { glyphs.sprite(s, in: frame, color: color.components) }

    /// A photo at least as large as wanted, unless it isn't that large itself. The GPU does the rest.
    mutating func photo(_ photo: Photo, for wanted: SIMD2<Float>) -> ImageAtlas.Place? {
        let whole = SIMD2(Float(photo.width), Float(photo.height))
        var step = 0, size = whole
        while all(size / 1.414_213_5 .>= wanted) || any(size .> Self.pictureSize) { size /= 1.414_213_5; step += 1 }
        let key = PhotoSize(photo: ObjectIdentifier(photo), step: step)
        if let h = photos[key], let place = pictures.place(of: h) { return place }
        let w = max(Int(size.x), 1), h = max(Int(size.y), 1)
        let bitmap = step == 0 ? photo.bitmap
            : photo.bitmap.resampled(width: w, height: h, from: Rect2D(minX: 0, minY: 0, maxX: whole.x, maxY: whole.y))
        photos[key] = keep(bitmap)
        return photos[key].flatMap { pictures.place(of: $0) }
    }
    mutating func keep(_ b: Bitmap) -> ImageAtlas.Handle? {
        let h = pictures.insert(width: b.width, height: b.height, pixels: b.pixels)
        if h == nil { isFull = true }
        return h
    }
}

extension Instance {
    /// A glyph or a symbol.
    init(_ s: Sprite, _ color: Color, space: Int) {
        let q = SIMD4<Float>(s.frame.minX, s.frame.minY, s.frame.minX + s.frame.width, s.frame.minY + s.frame.height) * 4
        let kind: Kind, range: Float
        switch s.kind {
        case .mask: kind = .mask; range = 0
        case .distance(let r): kind = .distance; range = r
        case .color: kind = .picture; range = 0
        }
        self.init(
            // What has colours of its own only takes over how much one sees through it.
            kind, SIMD4<Int16>(clamping: SIMD4<Int32>(q.rounded(.toNearestOrAwayFromZero))), kind == .picture ? Color.white.opacity(color.opacity) : color,
            space: space, other: range.bitPattern,
            source: SIMD4<UInt16>(truncatingIfNeeded: SIMD4(s.source.x, s.source.y, s.source.width, s.source.height)),
            detail: UInt8(truncatingIfNeeded: s.page))
    }
    /// A part of a page with photos and drawings, or all of what is at a place there.
    init(_ from: SIMD2<Float>, _ to: SIMD2<Float>, _ place: ImageAtlas.Place, part: SIMD2<Float> = SIMD2(1, 1), tint: Color = .white, isMirrored: Bool = false, space: Int) {
        let q = SIMD4(from.x, from.y, to.x, to.y) * 4, r = place.rect
        let size = SIMD2(Float(r.width), Float(r.height)), corner = SIMD2(Float(r.x), Float(r.y)) + size * (1 - part) / 2, seen = size * part
        self.init(
            .picture, SIMD4<Int16>(clamping: SIMD4<Int32>(q.rounded(.toNearestOrAwayFromZero))), tint, space: space, other: isMirrored ? 1 : 0,
            source: SIMD4<UInt16>(SIMD4(corner.x, corner.y, seen.x, seen.y).rounded(.toNearestOrAwayFromZero)),
            detail: UInt8(Atlas.glyphPages &+ place.page))
    }
}

extension DisplayList {
    /// A drawing as it was painted.
    struct Drawn { var drawing: Drawing, size: SIMD2<Int32>, handle: ImageAtlas.Handle }

    /// Adds a picture, as large as its box lets it be.
    mutating func paintArt(_ a: Art, of n: Int32, at p: SIMD2<Int32>, _ size: SIMD2<Int32>, space: Int, _ tree: borrowing Tree) {
        if reels.has(n) { if case .film = a.kind {} else if let r = reels[n] { reels[n] = nil; forget(r) } }
        guard size.x > 0, size.y > 0 else { return }
        let from = SIMD2<Float>(p), box = SIMD2<Float>(size)
        switch a.kind {
        case .symbol(let m):
            let ink = m.ink ?? tree.theme(at: n).text, isNew = tree.nodes[n].flags.contains(.isNew) && !tree.isQuiet
            let i = sign(m, for: n, mirrored: tree.boxes[n].isMirrored, isNew: isNew)
            add(Instance(.symbol, quarters(p, p &+ size), ink, space: space, other: UInt32(i)))
        case .mesh(let m): add(Instance(.mesh, quarters(p, p &+ size), .white, space: space, other: UInt32(glazier.mesh(m)), radius: view.quarters(tree.nodes[n].look.radius)))
        case .picture(let s, let color):
            let ink = color ?? tree.theme(at: n).text, frame = Rect2D(minX: from.x, minY: from.y, maxX: from.x + box.x, maxY: from.y + box.y)
            if let v = atlas.picture(s, ink, in: frame) { add(Instance(v, ink, space: space)) }
        case .photo(let photo):
            let whole = SIMD2(Float(photo.width), Float(photo.height)), k = box / whole
            guard all(whole .> 0) else { return }
            let wanted = a.fit == .stretch ? box : whole * (a.fit == .fit ? k.min() : k.max())
            guard let place = atlas.photo(photo, for: wanted) else { return }
            // What doesn't fit is cut off on both sides.
            let shown = pointwiseMin(wanted, box), corner = from + (box - shown) / 2
            add(Instance(corner, corner + shown, place, part: shown / wanted, tint: a.tint, isMirrored: a.isMirrored, space: space))
        case .film(let reel, let whole, let turns, _):
            guard all(whole .> 0), let slot = slot(of: reel, on: n) else { return }
            let k = box / whole, wanted = a.fit == .stretch ? box : whole * (a.fit == .fit ? k.min() : k.max())
            let shown = pointwiseMin(wanted, box), corner = from + (box - shown) / 2, part = shown / wanted, start = (1 - part) / 2
            add(Instance(
                .film, quarters(SIMD2<Int32>(corner), SIMD2<Int32>(corner + shown)), .white, space: space, other: UInt32(turns | (a.isMirrored ? 4 : 0)),
                source: SIMD4<UInt16>(SIMD4(start.x, start.y, part.x, part.y) * 65535), detail: UInt8(slot)))
        case .drawing(let drawing):
            if let place = place(of: drawing, on: n, SIMD2<Int32>(pointwiseMin(box, SIMD2(repeating: Atlas.pictureSize)))) {
                add(Instance(from, from + box, place, space: space))
            }
        }
    }

    /// The number of the film that an element shows. There is room for eight that can be seen at once.
    private mutating func slot(of r: Reel, on n: Int32) -> Int? {
        if reels[n] !== r { let last = reels[n]; reels[n] = r; if let last { forget(last) } }
        if let i = composition.films.firstIndex(where: { $0 === r }) { return i }
        isOther = true
        if let i = composition.films.firstIndex(where: { $0 == nil }) { composition.films[i] = r; return i }
        guard composition.films.count < 8 else { return nil }
        composition.films.append(r)
        return composition.films.count - 1
    }
    /// Makes room, unless another element still shows it.
    mutating func forget(_ r: Reel) {
        guard !reels.allSlots.contains(where: { reels[slot: $0] === r }), let i = composition.films.firstIndex(where: { $0 === r }) else { return }
        composition.films[i] = nil; isOther = true
    }

    /// Where a drawing is in the atlas. It is drawn if it isn't there in this size.
    private mutating func place(of d: Drawing, on n: Int32, _ size: SIMD2<Int32>) -> ImageAtlas.Place? {
        if let old = drawn[n] {
            if old.size == size, old.drawing == d, let p = atlas.pictures.place(of: old.handle) { return p }
            atlas.pictures.remove(old.handle)
            drawn[n] = nil
        }
        var c = Canvas(PixelRect(x: 0, y: 0, width: Int(size.x), height: Int(size.y)), transform: .scale(sx: view.scale, sy: view.scale))
        d.paint(on: &c, scale: view.scale)
        guard let h = atlas.keep(c.bitmap()) else { return nil }
        drawn[n] = Drawn(drawing: d, size: size, handle: h)
        return atlas.pictures.place(of: h)
    }

    // MARK: - For renderers

    /// Copies what is new in the pictures since the last time.
    mutating func takePatches(into all: inout [Delivery.Patch]) {
        var new: [(isColor: Bool, page: Int, area: PixelRect)] = []
        atlas.glyphs.takeChanges { new.append(($0, $1, $2)) }
        for i in 0..<atlas.pictures.pageCount {
            if let r = atlas.pictures.takeChanges(ofPage: i) { new.append((true, Atlas.glyphPages &+ i, r)) }
        }
        let size = atlas.glyphs.options.pageSize
        for (isColor, page, r) in new {
            let bytes = isColor ? 4 : 1
            func cut(_ from: Span<UInt8>) {
                let pixels = [UInt8](capacity: r.width &* r.height &* bytes) { to in
                    for y in r.y..<r.y &+ r.height {
                        let start = (y &* size &+ r.x) &* bytes
                        for i in start..<start &+ r.width &* bytes { to.append(from[i]) }
                    }
                }
                all.append(Delivery.Patch(page: page, isColor: isColor, x: r.x, y: r.y, width: r.width, height: r.height, pixels: pixels))
            }
            if !isColor { atlas.glyphs.masks.withPage(page, cut) }
            else if page < Atlas.glyphPages { atlas.glyphs.colors.withPage(page, cut) }
            else { atlas.pictures.withPage(page &- Atlas.glyphPages, cut) }
        }
    }
}
