// GalleryPages/LanguagesPage.swift
// Every script, and what languages do with the same things.

import LocaleKit
import Loom
import LoomCharts
import LoomViews

private struct Friend: Identifiable { let id: Int, name: String, birthday: Day, owes: Double }
private let friends = [("Zoë", 1991, 3, 21, 12.5), ("Åsa", 1984, 7, 2, 0), ("Émile", 2001, 11, 30, 1240), ("Eve", 1979, 1, 5, 7.2), ("Ödön", 1996, 9, 14, 88), ("Olga", 1988, 12, 24, 31), ("Анна", 1993, 5, 9, 4.75), ("李娜", 1999, 2, 26, 63)]
    .enumerated().map { Friend(id: $0, name: $1.0, birthday: Day($1.1, $1.2, $1.3), owes: $1.4) }
private let texts = [
    "The quick brown fox jumps over the lazy dog.", "كل إنسان يولد حرا ومتساويا في الكرامة والحقوق.", "כל בני האדם נולדו בני חורין ושווים בערכם ובזכויותיהם.",
    "すべての人間は、生まれながらにして自由であり、かつ、尊厳と権利とについて平等である。", "सभी मनुष्यों को गौरव और अधिकारों के मामले में जन्मजात स्वतन्त्रता और समानता प्राप्त है।",
    "มนุษย์ทั้งหลายเกิดมามีอิสระและเสมอภาคกันในเกียรติศักดิ์และสิทธิ", "👩‍🚀 👨‍👩‍👧‍👦 🏳️‍🌈 🇮🇳",
]

struct LanguagesPage: View {
    @State private var language = "en"
    @State private var day = Day(2026, 12, 27)
    @State private var chosen: Int?
    @State private var search = ""

    private var locale: Locale { Locale(language) }
    private func line(_ title: String, _ text: String) -> some View { LabeledContent(title) { Text(text).monospacedDigit() } }

    var body: some View {
        let l = locale, m = Moment(day, Time(18, 5)), found = Collator(l, isNumeric: true).sorted(friends) { $0.name }.filter { l.finds(search, in: $0.name) }
        Sheet("Languages", "Every script, set by the same code, in every direction. And what a language says about the same things.") {
            Section { VStack(alignment: .leading, spacing: 14) { ForEach(texts, id: { $0 }) { Text($0).font(TextLook(17)) } } }
            Section("The same in") {
                Picker("Language", selection: $language, options: ["en", "de", "sv", "pl", "ar", "he", "fa", "hi", "ja", "zh"]) { Locale($0).name }
                DatePicker("Day", selection: $day)
                line("A date", l.text(day, .full))
                line("With a time", l.text(m, .long.time(.short)))
                line("Two weeks", l.text(day, to: day + 14))
                line("Near", l.text([-1, 0, 1].map { l.relative($0, .day) }))
                line("Money", l.text(1_234_567.5, .currency(l.currency.isEmpty ? "USD" : l.currency)))
                line("In short", l.text(1_234_567, .decimal.compact(.wide)))
                line("Far", l.text(384_400, .unit(.kilometer, .wide)))
            }
            Section("In its order") {
                SearchField(text: $search)
                VStack(spacing: 4) {
                    ForEach(found) { f in HStack { Text(f.name); Spacer(); Text(l.text(f.birthday, .dateTime.day().month(.wide))).secondary() } }
                }
            }
        }
    }
}
