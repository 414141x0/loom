// LoomCharts/Chart.swift
// Charts as views.

public import Loom
import LoomLayout
public import LocaleKit
public import LoomViews

/// Values as a picture.
///
///     Chart("Steps", days, x: { $0.name }) {
///         Bars("Steps") { $0.steps }
///         Limit("Goal", at: 8_000)
///     }
///
/// Colours, round numbers at the side, a legend where it is needed, and the numbers of the row that is pointed at come by themselves. Each
/// row can also be heard, and read by agents, and a button shows all of them as a table.
public struct Chart<Row>: Primitive {
    /// How rows are put side by side.
    private enum Along { case names((Row) -> String), numbers((Row) -> Double, (Double) -> String), days((Row) -> Day) }
    let title: String, rows: [Row], marks: [Mark<Row>]
    private let along: Along
    private var summary = "", isStacked = false, range: ClosedRange<Double>?, format: ((Double) -> String)?

    /// Rows with names. Each has as much room as the others.
    /// - Parameter x: What a row is called.
    public init(_ title: String = "", _ rows: [Row], x: @escaping (Row) -> String, @ChartBuilder<Row> marks: () -> [Mark<Row>]) {
        self.title = title; self.rows = rows; along = .names(x); self.marks = marks()
    }
    /// Rows with places, such as times, in ascending order. They are as far from each other as their numbers are.
    /// - Parameter label: What a place is called.
    public init(
        _ title: String = "", _ rows: [Row], at x: @escaping (Row) -> Double, label: @escaping (Double) -> String, @ChartBuilder<Row> marks: () -> [Mark<Row>]
    ) {
        self.title = title; self.rows = rows; along = .numbers(x, label); self.marks = marks()
    }

    /// Rows with days, in ascending order. Weeks, months or years are marked below, as many as there is room for, in the language of the interface.
    ///
    ///     Chart("Weight", entries, day: { $0.day }) { Line("Weight") { $0.kilograms } }
    public init(_ title: String = "", _ rows: [Row], day: @escaping (Row) -> Day, @ChartBuilder<Row> marks: () -> [Mark<Row>]) {
        self.title = title; self.rows = rows; along = .days(day); self.marks = marks()
    }

    private func with(_ change: (inout Chart) -> Void) -> Chart { var c = self; change(&c); return c }
    /// What there is to see, in a sentence. It is what most people read, and all that some do.
    public func summary(_ text: String) -> Chart { with { $0.summary = text } }
    /// Puts bars on top of each other, where their sum counts more than each of them.
    public func stacked() -> Chart { with { $0.isStacked = true } }
    /// The values at the bottom and at the top. Say so where they mean something, such as 0 to 100 %. Otherwise they follow the values.
    public func range(_ r: ClosedRange<Double>) -> Chart { with { $0.range = r } }
    /// How a value is written, such as with its unit.
    public func format(_ f: @escaping (Double) -> String) -> Chart { with { $0.format = f } }

    private func plot(_ theme: Theme, _ locale: Locale) -> Plot {
        var p = Plot()
        p.locale = locale
        p.title = title; p.summary = summary; p.isStacked = isStacked; p.range = range; p.format = format
        let n = max(rows.count, 1)
        switch along {
        case .names(let name):
            p.names = rows.map(name); p.places = rows.indices.map { (Float($0) + 0.5) / Float(n) }
            p.marks = zip(p.places, p.names).map { ($0, $1) }
        case .numbers(let x, let label):
            let all = rows.map(x), s = Scale((all.first ?? 0)...max(all.last ?? 1, all.first ?? 0), count: 5, isRounded: false)
            p.names = all.map(label); p.places = all.map(s.place); p.isBanded = false
            p.marks = s.ticks.map { (s.place($0), label($0)) }
        case .days(let day):
            let all = rows.map(day), from = all.first ?? Day(number: 0), to = max(all.last ?? from, from + 1), t = TimeTicks(from, to, locale), length = Float(to - from)
            let exact = DateFormatter(locale, .medium)
            p.names = all.map(exact.text); p.places = all.map { Float($0 - from) / length }; p.isBanded = false
            p.marks = t.all.map { (Float($0.day - from) / length, $0.name) }
        }
        // A colour belongs to a series, however many others there are.
        for (i, m) in marks.enumerated() {
            if case .limit(let v) = m.kind { p.limits.append((m.name, v)); continue }
            let kind: Plot.Kind = switch m.kind { case .bars, .limit: .bars; case .line: .line; case .area: .area; case .dots: .dots }
            p.series.append(Plot.Series(kind: kind, name: m.name, color: m.color ?? Palette.color(i, isDark: theme.isLight), style: m.style, values: rows.map(m.value)))
        }
        return p
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let theme = ui.theme, locale = ui.locale, p = Scope.reading(&ui) { plot(theme, locale) }
        ui.apart(box) { $0.chart(p) }
    }
}

/// How something went lately, as small as a word. It has no numbers: say the last one next to it.
public struct Sparkline: Primitive {
    let label: String, values: [Double], color: Color?
    /// - Parameter label: What it shows, for those who can't see it.
    public init(_ label: String, _ values: [Double], color: Color? = nil) { self.label = label; self.values = values; self.color = color }
    public func _make(_ box: Box, _ ui: inout UI) {
        let color = color ?? ui.theme.accent, values = values, low = values.min() ?? 0, span = max((values.max() ?? 1) - low, .leastNormalMagnitude), isMirrored = ui.isMirrored
        ui.apart(box) { ui in
            ui.drawing(label: label, Style.size(72, 22)) { d, _ in
                let line = values.enumerated().map { i, v in
                    let x = 4 + Float(i) / Float(max(values.count - 1, 1)) * (d.width - 8)
                    return SIMD2(isMirrored ? d.width - x : x, 4 + Float(1 - (v - low) / span) * (d.height - 8))
                }
                d.line(line, color, width: 1.8)
                if let last = line.last { d.dot(last, radius: 3, color) }
            }
        }
    }
}

/// Parts of a whole, side by side in one bar.
///
///     Shares("Storage", [("Photos", 48), ("Apps", 31), ("Free", 49)]) { "\(Int($0)) GB" }
public struct Shares: Primitive {
    let title: String, parts: [(name: String, value: Double)], format: (Double) -> String
    /// - Parameter parts: Up to eight. What is left over goes into one of them.
    public init(_ title: String, _ parts: [(String, Double)], format: @escaping (Double) -> String) {
        self.title = title; self.parts = parts.prefix(Palette.count).map { (name: $0.0, value: max($0.1, 0)) }; self.format = format
    }
    public func _make(_ box: Box, _ ui: inout UI) {
        let isDark = ui.theme.isLight, whole = max(parts.reduce(0) { $0 + $1.value }, .leastNormalMagnitude)
        ui.apart(box) { ui in
            ui.group(title, Style.width(.fill).gap(9).align(.stretch)) { ui in
                ui.text(title, .heading)
                ui.reader(Style.width(.fill).height(20)) { ui, w, h in
                    let room = w - 2 * Float(parts.count - 1)
                    ui.row(Style.fills().gap(2)) { ui in
                        for (i, p) in parts.enumerated() where p.value > 0 {
                            let c = Palette.color(i, isDark: isDark)
                            ui.with(id: p.name) { $0.row(Style.size(max(Float(p.value / whole) * room, 1), h).radius(5).fill(c.lighter(0.16), c).moves()) { _ in } }
                        }
                    }
                }
                ui.wrap(.gap(16, lines: 5).width(.fill)) { ui in
                    for (i, p) in parts.enumerated() {
                        ui.with(id: p.name) { ui in
                            ui.row(.gap(6).align(.center), name: p.name) { ui in
                                ui.row(Style.size(9, 9).radius(2.5).fill(Palette.color(i, isDark: isDark))) { _ in }
                                ui.text(p.name, .caption); ui.text(format(p.value), TextLook.caption.secondary.tabular)
                            }
                        }
                    }
                }
            }
        }
    }
}
