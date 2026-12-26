// LoomCharts/Plot.swift
// A chart, made of elements. It knows nothing of where its values come from.

import Loom
import LoomFlow
import LoomFoundation

/// Everything that a chart shows, looked up and counted.
nonisolated struct Plot {
    enum Kind { case bars, line, area, dots }
    struct Series { var kind: Kind, name: String, color: Color, values: [Double?] }
    var title = "", summary = ""
    /// What the rows are called, and where they are from 0 to 1.
    var names: [String] = [], places: [Float] = []
    /// What stands below, and where.
    var marks: [(at: Float, name: String)] = []
    /// Whether each row has a part of the width to itself.
    var isBanded = true
    var isStacked = false
    var series: [Series] = [], limits: [(name: String, value: Double)] = []
    /// What the values have to fit into, if the chart was told.
    var range: ClosedRange<Double>?
    var format: ((Double) -> String)?
    var locale = Locale()

    func text(_ v: Double?) -> String {
        guard let v else { return "–" }
        return format?(v) ?? locale.text(v, digits: v == v.rounded() ? 0 : v.magnitude < 10 ? 2 : 1)
    }
    /// The smallest and the largest value. Lengths are compared from 0, places aren't.
    var span: ClosedRange<Double> {
        if let range { return range }
        var low = Double.infinity, high = -Double.infinity
        func add(_ v: Double) { low = min(low, v); high = max(high, v) }
        for s in series {
            if s.kind == .bars || s.kind == .area { add(0) }
            if !isStacked { for case let v? in s.values { add(v) } }
        }
        if isStacked { for i in names.indices { add(0); add(series.reduce(0) { $0 + max($1.values[i] ?? 0, 0) }) } }
        for l in limits { add(l.value) }
        return low <= high ? low...high : 0...1
    }
    /// All that is known of a row, in words.
    func says(_ i: Int) -> String {
        if series.count == 1 { return text(series[0].values[i]) }
        return series.map { "\($0.name) \(text($0.values[i]))" }.joined(separator: ", ")
    }
}

extension UI {
    mutating func chart(_ p: Plot) {
        let chosen = state(Int?.none), isTable = state(false)
        let title = [p.title, p.summary].filter { !$0.isEmpty }.joined(separator: ". ")
        group(title.isEmpty ? "Chart" : title, Style.fills().gap(8).align(.stretch)) { ui in
            ui.row(Style.width(.fill).gap(8).align(.start)) { ui in
                ui.column(.gap(2)) { ui in
                    if !p.title.isEmpty { ui.text(p.title, .heading) }
                    if !p.summary.isEmpty { ui.text(p.summary, TextLook.body.secondary) }
                }
                ui.spacer()
                // The numbers themselves, for those who want them exactly or can't read a picture.
                let isOn = ui[isTable]
                ui.button(isOn ? "Show the chart" : "Show the numbers", symbol: isOn ? .chart : .list, .bare, showsTitle: false) { $0[isTable].toggle() }
            }
            if p.series.count + p.limits.count > 1 { ui.legend(p) }
            if ui[isTable] { ui.table(p) } else {
                ui.reader(Style.fills().minimum(height: 190)) { ui, w, h in ui.plot(p, w, h, chosen) }
            }
        }
    }

    private mutating func legend(_ p: Plot) {
        wrap(.gap(14, lines: 4).width(.fill)) { ui in
            for (i, s) in p.series.enumerated() {
                ui.with(id: i) { ui in
                    ui.row(.gap(6).align(.center)) { ui in ui.key(s); ui.text(s.name, TextLook.caption.secondary) }
                }
            }
            for l in p.limits {
                ui.with(id: l.name) { ui in
                    ui.row(.gap(6).align(.center)) { ui in
                        ui.row(.gap(2)) { ui in for i in 0..<3 { ui.with(id: i) { ui in ui.row(Style.size(4, 1.5).fill(ui.theme.secondary)) { _ in } } } }
                        ui.text("\(l.name) \(p.text(l.value))", TextLook.caption.secondary)
                    }
                }
            }
        }
    }
    /// What a series looks like, in small. Its form says something as well, not only its colour.
    private mutating func key(_ s: Plot.Series) {
        let form = switch s.kind { case .bars: Style.size(9, 9).radius(2.5); case .area: Style.size(12, 7).radius(2); case .line: Style.size(12, 2.5).radius(1.2); case .dots: Style.size(8, 8).circle() }
        row(form.fill(s.color)) { _ in }
    }

    private mutating func table(_ p: Plot) {
        let numbers = TextLook.body.tabular.aligned(.end).lines(1), cell = Style.width(.fill)
        scroll("Numbers", Style.width(.fill).height(.points(190))) { ui in
            func line(_ ui: inout UI, _ name: String, _ all: [String], _ look: TextLook, isOdd: Bool) {
                ui.row(Style.width(.fill).padding(8, 4).gap(10).radius(6).fill(isOdd ? ui.theme.text.opacity(0.045) : .clear), name: name) { ui in
                    ui.text(name, look.aligned(.start), cell)
                    for (k, t) in all.enumerated() { ui.with(id: k) { $0.text(t, look, cell) } }
                }
            }
            line(&ui, "", p.series.map(\.name), numbers.size(11).bold, isOdd: false)
            for i in p.names.indices { ui.with(id: i) { line(&$0, p.names[i], p.series.map { p.text($0.values[i]) }, numbers, isOdd: i % 2 == 0) } }
        }
    }

    // MARK: - The picture

    private mutating func plot(_ p: Plot, _ width: Float, _ height: Float, _ chosen: Cell<Int?>) {
        let top: Float = 8, bottom: Float = 22, high = max(height - top - bottom, 20)
        let scale = Scale(p.span, count: max(Int(high / 46), 2), isRounded: p.range == nil)
        let words = scale.ticks.map { p.format?($0) ?? scale.text($0, in: p.locale) }
        // Values stand where reading ends, so that the picture begins where the title does.
        let wide = max(width - Float(words.map(\.count).max() ?? 0) * 6.6 - 10, 20)
        let g = Geometry(plot: p, scale: scale, top: top, all: width, width: wide, height: high, isMirrored: isMirrored)
        let theme = theme, small = TextLook.caption.secondary.lines(1), now = p.names.indices.contains(self[chosen] ?? -1) ? self[chosen] : nil
        canvas(.fills()) { ui in
            for (v, word) in zip(scale.ticks, words) {
                ui.with(id: v) { ui in
                    let y = g.y(v)
                    ui.row(Style.size(wide, 1).place(g.left(0, wide), y - 0.5).fill(v == 0 ? theme.text.opacity(0.4) : theme.separator)) { _ in }
                    ui.caption(word, small.tabular, .place(g.left(wide + 8, 0) - (g.isMirrored ? Float(word.count) * 6.4 : 0), y - 7.5))
                }
            }
            ui.bars(g, now)
            ui.lines(g)
            for l in p.limits {
                ui.with(id: l.name) { ui in
                    ui.drawing(Style.size(wide, 4).place(g.left(0, wide), g.y(l.value) - 2)) { d, _ in
                        var line = Path()
                        line.moveTo(Point(x: 0, y: 2)); line.lineTo(Point(x: d.width, y: 2))
                        d.stroke(line, theme.secondary, width: 1.5, isRound: false, dashes: [6, 4])
                    }
                }
            }
            ui.names(g, small)
            if let now { ui.crosshair(g, now) }
            ui.columns(g, chosen)
            if let now { ui.card(g, now) }
        }
    }

    private mutating func bars(_ g: Geometry, _ now: Int?) {
        let p = g.plot, all = p.series.filter { $0.kind == .bars }
        if all.isEmpty { return }
        let zero = g.y(max(g.scale.from, 0)), band = g.width / Float(max(p.names.count, 1)), side = p.isStacked ? 1 : Float(all.count)
        let gap: Float = band > 8 ? 2 : 0, one = max(min((band * 0.66 - gap * (side - 1)) / side, 32), 1), group = one * side + gap * (side - 1), radius = min(4, one / 2)
        /// All on one side of 0. Bars are as long as there is room, and pushed out as far as they count: that costs nothing while they move.
        func half(_ ui: inout UI, isUp: Bool) {
            let room = isUp ? zero - g.top : g.top + g.height - zero
            if room < 1 { return }
            ui.canvas(Style.size(g.width, room).place(g.left(0, g.width), isUp ? g.top : zero).clipped()) { ui in
                for i in p.names.indices {
                    ui.with(id: p.names[i]) { ui in
                        for (k, s) in all.enumerated() {
                            guard let v = s.values[i], isUp ? v > 0 : v < 0 else { continue }
                            let long = min((g.y(v) - zero).magnitude, room), x = g.x(i) - group / 2 + Float(k) * (one + gap), away = isUp ? room - long : long - room
                            ui.with(id: k) { ui in
                                ui.row(
                                    Style.size(one, room + radius).place(g.isMirrored ? g.width - x - one : x, isUp ? 0 : -radius).radius(radius).fill(s.color.lighter(0.16), s.color)
                                        .offset(0, away).opacity(now == nil || now == i ? 1 : 0.45).moves()
                                        .transition(.move(isUp ? .bottom : .top).delay(Double(min(i, 20)) * 0.015).always())) { _ in }
                            }
                        }
                    }
                }
            }
        }
        if !p.isStacked { with(id: 1) { half(&$0, isUp: true) }; with(id: -1) { half(&$0, isUp: false) }; return }
        for i in p.names.indices {
            with(id: p.names[i]) { ui in
                var sum = 0.0
                for (k, s) in all.enumerated() {
                    guard let v = s.values[i], v > 0 else { continue }
                    let y = g.y(sum + v), long = g.y(sum) - y
                    sum += v
                    // Two parts touch with a gap between them, so that they are two for everyone.
                    ui.with(id: k) { ui in
                        ui.row(Style.size(one, max(long - 2, 1)).place(g.left(g.x(i) - one / 2, one), y).radius(min(3, long / 3)).fill(s.color.lighter(0.1), s.color).opacity(now == nil || now == i ? 1 : 0.45).moves()) { _ in }
                    }
                }
            }
        }
    }

    private mutating func lines(_ g: Geometry) {
        let p = g.plot, ring = theme.canvas
        for (k, s) in p.series.enumerated() where s.kind != .bars {
            with(id: k) { ui in
                // A little larger than the plot, so that nothing is cut off at its edges.
                ui.drawing(Style.size(g.width + 12, g.height + 12).place(g.left(0, g.width) - 6, g.top - 6)) { d, _ in
                    func point(_ i: Int, _ v: Double) -> Point { Point(x: 6 + (g.isMirrored ? g.width - g.x(i) : g.x(i)), y: g.y(v) - g.top + 6) }
                    if s.kind == .dots {
                        for (i, v) in s.values.enumerated() { if let v {
                            let c = point(i, v)
                            d.fill(Path(circle: c, radius: 5.5), ring); d.fill(Path(circle: c, radius: 4), s.color)
                        } }
                        return
                    }
                    for run in g.runs(of: s.values) {
                        var line = Path()
                        for (n, i) in run.enumerated() { let c = point(i, s.values[i] ?? 0); if n == 0 { line.moveTo(c) } else { line.lineTo(c) } }
                        if s.kind == .area, let first = run.first, let last = run.last {
                            let base = Double(max(g.scale.from, 0))
                            var under = line
                            under.lineTo(point(last, base)); under.lineTo(point(first, base)); under.close()
                            d.fill(under, s.color.opacity(0.16))
                        }
                        if run.count == 1, let i = run.first { d.fill(Path(circle: point(i, s.values[i] ?? 0), radius: 3), s.color) }
                        d.stroke(line, s.color, width: 2)
                    }
                    // Where it has got to.
                    if let i = s.values.lastIndex(where: { $0 != nil }), let v = s.values[i] {
                        d.fill(Path(circle: point(i, v), radius: 5.5), ring); d.fill(Path(circle: point(i, v), radius: 4), s.color)
                    }
                }
            }
        }
    }

    private mutating func names(_ g: Geometry, _ look: TextLook) {
        let marks = g.plot.marks, widest = Float(marks.map(\.name.count).max() ?? 0) * 6.4 + 10
        let step = max(Int((widest * Float(marks.count) / max(g.width, 1)).rounded(.up)), 1), room = max(g.width / Float(max(marks.count, 1)) * Float(step), widest)
        for (i, m) in marks.enumerated() where i % step == 0 {
            with(id: i) { ui in
                let x = min(max(m.at * g.width - room / 2, -room / 2 + widest / 2 - 5), g.width - room / 2 - widest / 2 + 14)
                ui.caption(m.name, look.aligned(.center), Style.width(room).place(g.left(x, room), g.top + g.height + 6))
            }
        }
    }

    // MARK: - Looking closer

    private mutating func crosshair(_ g: Geometry, _ i: Int) {
        let p = g.plot, canvas = theme.canvas, isAlone = !p.series.contains { $0.kind != .bars }
        if !isAlone { row(Style.size(1, g.height).place(g.left(g.x(i) - 0.5, 1), g.top).fill(theme.text.opacity(0.35))) { _ in } }
        for (k, s) in p.series.enumerated() where s.kind != .bars {
            guard let v = s.values[i] else { continue }
            with(id: k) { $0.row(Style.size(11, 11).place(g.left(g.x(i) - 5.5, 11), g.y(v) - 5.5).circle().fill(s.color).border(canvas, 2)) { _ in } }
        }
    }
    /// One place to point at for each row, as high as the chart, which also says what the row is. A dot is too small to be hit.
    private mutating func columns(_ g: Geometry, _ chosen: Cell<Int?>) {
        for (n, c) in g.columns().enumerated() {
            with(id: n) { ui in
                ui.group(g.plot.names[c.row], Style.size(c.width, g.height + g.top).place(g.left(c.x, c.width), 0)) { ui in
                    ui.value(g.plot.says(c.row))
                    ui.onHover { isOver, e in if isOver { e[chosen] = c.row } else if e[chosen] == c.row { e[chosen] = nil } }
                    ui.onTouch { isDown, e in if isDown { e[chosen] = c.row } }
                }
            }
        }
    }
    private mutating func card(_ g: Geometry, _ i: Int) {
        let p = g.plot, longest = p.series.map { $0.name.count + p.text($0.values[i]).count }.max() ?? 0
        let width = max(Float(longest) * 6.6 + 46, Float(p.names[i].count) * 7 + 24), x = g.x(i), isBefore = x > g.width / 2
        with(id: "card") { ui in
            // It leaves the place that it is about free.
            ui.column(Style.width(width).padding(11, 8).gap(3).radius(13).align(.stretch).glass(.floating).place(g.left(isBefore ? max(x - width - 26, 0) : x + 26, width), g.top).moves(.snappy).transition(.opacity)) { ui in
                ui.caption(p.names[i], TextLook.caption.secondary)
                for (k, s) in p.series.enumerated() {
                    ui.with(id: k) { ui in
                        ui.row(Style.width(.fill).gap(6).align(.center)) { ui in ui.key(s); ui.caption(s.name, .caption); ui.spacer(); ui.caption(p.text(s.values[i]), TextLook.body.bold.tabular) }
                    }
                }
            }
        }
    }
}

/// Where everything is.
nonisolated struct Geometry {
    let plot: Plot, scale: Scale, top: Float, all: Float, width: Float, height: Float, isMirrored: Bool
    func y(_ v: Double) -> Float { top + height * (1 - scale.place(v)) }
    /// The middle of a row, from where reading starts.
    func x(_ i: Int) -> Float { plot.places[i] * width }

    /// From the left, for something that is this far from where reading starts.
    func left(_ x: Float, _ wide: Float) -> Float { isMirrored ? all - x - wide : x }

    /// The rows between which a line goes. Where there are more than anyone can see, the highest and the lowest of each point of the width stay.
    func runs(of values: [Double?]) -> [[Int]] {
        var all: [[Int]] = [], run: [Int] = []
        for i in values.indices { if values[i] != nil { run.append(i) } else if !run.isEmpty { all.append(run); run = [] } }
        if !run.isEmpty { all.append(run) }
        if values.count < Int(width) * 2 { return all }
        return all.map { run in
            var few: [Int] = [], i = 0
            while i < run.count {
                let at = Int(x(run[i]))
                var low = run[i], high = run[i], last = run[i]
                while i < run.count, Int(x(run[i])) == at {
                    let v = values[run[i]] ?? 0
                    if v < values[low] ?? 0 { low = run[i] }
                    if v > values[high] ?? 0 { high = run[i] }
                    last = run[i]; i += 1
                }
                for k in [min(low, high), max(low, high), last] where few.last != k && k >= few.last ?? 0 { few.append(k) }
            }
            return few
        }
    }
    /// What can be pointed at. Not more than there is room for.
    func columns() -> [(row: Int, x: Float, width: Float)] {
        let n = plot.places.count, most = max(Int(width / 6), 1)
        let rows = n <= most ? Array(plot.places.indices) : (0..<most).map { $0 * (n - 1) / max(most - 1, 1) }
        return rows.indices.map { k in
            let from = k == 0 ? 0 : (x(rows[k - 1]) + x(rows[k])) / 2, to = k == rows.count - 1 ? width : (x(rows[k]) + x(rows[k + 1])) / 2
            return (rows[k], from, max(to - from, 0))
        }
    }
}
extension Path {
    init(circle c: Point, radius r: Float) {
        self.init()
        let k = r * 0.5523
        moveTo(Point(x: c.x + r, y: c.y))
        cubicTo(c1: Point(x: c.x + r, y: c.y + k), c2: Point(x: c.x + k, y: c.y + r), to: Point(x: c.x, y: c.y + r))
        cubicTo(c1: Point(x: c.x - k, y: c.y + r), c2: Point(x: c.x - r, y: c.y + k), to: Point(x: c.x - r, y: c.y))
        cubicTo(c1: Point(x: c.x - r, y: c.y - k), c2: Point(x: c.x - k, y: c.y - r), to: Point(x: c.x, y: c.y - r))
        cubicTo(c1: Point(x: c.x + k, y: c.y - r), c2: Point(x: c.x + r, y: c.y - k), to: Point(x: c.x + r, y: c.y))
        close()
    }
}
