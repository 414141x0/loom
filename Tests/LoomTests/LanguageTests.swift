import LocaleKit
@testable import Loom
@testable import LoomCharts
import LoomSystem
@testable import LoomViews
import Testing

@MainActor @Suite(.serialized) struct LanguageTests {
    private func interface(_ view: some View, _ language: String, today: Day? = nil) -> UI {
        var ui = UI(fonts: fonts) { ui in ui.show { view } }
        ui.setLocale(Locale(language))
        if let today { ui.setToday(today) }
        ui.settle(600)
        return ui
    }

    @Test func `texts write numbers and dates as the language does`() {
        let v = VStack { Text(1234.5, format: .currency("EUR")); Text(Day(2026, 3, 9), format: .long); Text(list: ["a", "b", "c"]); Text("Due ") + Text(Day(2026, 3, 9), format: .long).bold() }
        var en = interface(v, "en"), de = interface(v, "de")
        #expect(en.labels.contains("€1,234.50") && en.labels.contains("March 9, 2026") && en.labels.contains("a, b, and c"))
        let german = de.labels
        #expect(german.contains("1.234,50\u{A0}€"), "\(german)")
        #expect(german.contains("9. März 2026") && german.contains("a, b und c") && german.contains("Due 9. März 2026"))
    }

    @Test func `a change of the language makes the texts again`() {
        var ui = interface(Text(Day(2026, 3, 9), format: .long), "en")
        ui.setLocale(Locale("fr")); ui.settle(600)
        #expect(ui.labels.contains("9 mars 2026"))
    }

    @Test func `a search finds what differs only by accents`() {
        #expect(Locale("en").finds("zoe", in: "Zoë Miller") && Locale("en").finds("", in: "x") && !Locale("en").finds("zob", in: "Zoë"))
    }

    @Test func `a day is chosen from a month, within its range`() {
        struct Due: View {
            @State var day = Day(2026, 12, 27)
            var body: some View { VStack { Text("due \(day.number - Day(2026, 12, 1).number + 1)"); DatePicker("Due", selection: $day, in: Day(2026, 12, 10)...Day(2027, 1, 31), appearance: .graphical) } }
        }
        var ui = interface(Due(), "en", today: Day(2026, 12, 27))
        #expect(ui.labels.contains("due 27") && ui.labels.contains("December 2026"))
        ui.press("Tuesday, December 15, 2026")
        #expect(ui.labels.contains("due 15"))
        ui.press("Next month")
        #expect(ui.labels.contains("January 2027") && !ui.labels.contains("December 2026"))
        ui.press("Friday, January 1, 2027")
        #expect(ui.labels.contains("due 32"))
    }

    @Test func `a table follows the alphabet of the language`() {
        struct Name: Identifiable { let id: Int, name: String }
        let rows = ["Zorn", "Ärla", "Adam", "Room 10", "Room 9"].enumerated().map { Name(id: $0, name: $1) }
        func order(_ language: String) -> [String] {
            var ui = interface(Table("Names", rows: rows, selection: Binding.constant(Int?.none), columns: [TableColumn("Name", isAlphabetical: true) { $0.name }]).frame(height: 300), language)
            ui.press("Name")
            return ui.labels.filter { l in rows.contains { $0.name == l } }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        }
        #expect(order("de") == ["Adam", "Ärla", "Room 9", "Room 10", "Zorn"])
        #expect(order("sv") == ["Adam", "Room 9", "Room 10", "Zorn", "Ärla"])
    }

    @Test func `days are marked where weeks, months and years begin`() {
        let en = Locale("en")
        #expect(TimeTicks(Day(2026, 1, 1), Day(2026, 1, 5), en).all.map(\.name) == ["Jan 1", "Jan 2", "Jan 3", "Jan 4", "Jan 5"])
        #expect(TimeTicks(Day(2025, 11, 10), Day(2026, 3, 20), en).all.map(\.name) == ["Dec", "2026", "Feb", "Mar"])
        #expect(TimeTicks(Day(2000, 1, 1), Day(2026, 1, 1), en).all.map(\.name) == ["2000", "2005", "2010", "2015", "2020", "2025"])
        for n in [1, 2, 6, 7, 12, 13, 40, 84, 85, 200, 370, 1000, 4000, 40_000] {
            let t = TimeTicks(Day(2023, 5, 17), Day(2023, 5, 17) + n, en).all
            #expect((1...8).contains(t.count), "\(n) days have \(t.count) marks")
        }
    }

    @Test func `the clocks of a place are known`() throws {
        let tokyo = try #require(Zone.named("Asia/Tokyo"))
        #expect(tokyo.moment(at: 0) == Moment(Day(1970, 1, 1), Time(9, 0)))
        #expect(Zone.named("../../../etc/passwd") == nil && Zone.named("") == nil)
    }
}
