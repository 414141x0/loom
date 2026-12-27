// LoomViews/Dates.swift
// Days, and how to choose one.

public import Loom
public import LocaleKit
import LoomFoundation
import LoomLayout
import VectorSymbols

/// A day that can be chosen from a month, in the calendar of the language.
///
///     DatePicker("Due", selection: $due, in: today...(today + 365))
public struct DatePicker: View {
    public enum Appearance: Sendable {
        /// The day, and a month that opens when it is pressed.
        case compact
        /// The month itself.
        case graphical
    }
    let title: String, range: ClosedRange<Day>?, appearance: Appearance
    @Binding var selection: Day
    @State private var isOpen = false
    @Environment({ $0.locale }) private var locale
    public init(_ title: String, selection: Binding<Day>, in range: ClosedRange<Day>? = nil, appearance: Appearance = .compact) {
        self.title = title; _selection = selection; self.range = range; self.appearance = appearance
    }
    public var body: some View {
        if appearance == .graphical { Month(selection: $selection, range: range).group(title) }
        else {
            LabeledContent(title) {
                Button(locale.text(selection, .medium), symbol: .calendar) { isOpen = true }
                    .popover(title, isPresented: $isOpen) { Month(selection: $selection, range: range).padding(8) }
            }
        }
    }
}

/// A month, a week in each row.
private struct Month: View {
    @Binding var selection: Day
    let range: ClosedRange<Day>?
    /// How many months it is away from that of the day that is chosen.
    @State private var turned = 0
    @Environment({ $0.locale }) private var locale
    @Environment({ $0.today }) private var today
    @Environment({ $0.theme }) private var theme

    var body: some View {
        let calendar = locale.calendar, middle = calendar.day(selection, adding: turned), first = middle - (calendar.date(of: middle).day - 1), last = calendar.day(first, adding: 1) - 1
        let start = first - (first.weekday - locale.firstWeekday + 7) % 7
        let heads = DateFormatter(locale, .dateTime.weekday(.narrow)), numbers = DateFormatter(locale, pattern: "d"), names = DateFormatter(locale, .full)
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                Text(first, format: .dateTime.year().month(.wide)).font(.heading).padding(.leading, 8)
                Spacer(minLength: 12)
                if let today, turned != 0 || selection != today, allows(today) { Button(locale.relative(0, .day)) { choose(today) } }
                Button("Previous month", symbol: .chevronBack) { turned -= 1 }.titles(false).disabled(range.map { first <= $0.lowerBound } ?? false)
                Button("Next month", symbol: .chevronForward) { turned += 1 }.titles(false).disabled(range.map { last >= $0.upperBound } ?? false)
            }
            .buttonStyle(.borderless)
            HStack(spacing: 0) {
                ForEach(0..<7) { i in Text(heads.text(start + i)).font(TextLook.caption.bold).secondary().frame(width: 36, height: 20) }
            }
            // Always six weeks, so that nothing jumps from month to month.
            VStack(spacing: 2) {
                ForEach(0..<6) { w in
                    HStack(spacing: 0) {
                        ForEach(0..<7) { i in
                            let d = start + (w * 7 + i)
                            if d < first || d > last { EmptyView().frame(width: 36, height: 34) }
                            else { DayButton(name: names.text(d), number: numbers.text(d), isChosen: d == selection, isToday: d == today, isFree: locale.isWeekend(d.weekday)) { choose(d) }.disabled(!allows(d)) }
                        }
                    }
                }
            }
        }
        .frame(width: 252)
    }
    private func allows(_ d: Day) -> Bool { range?.contains(d) ?? true }
    private func choose(_ d: Day) { selection = d; turned = 0 }
}
private struct DayButton: View {
    let name: String, number: String, isChosen: Bool, isToday: Bool, isFree: Bool, choose: () -> Void
    @Environment({ $0.theme }) private var theme
    var body: some View {
        Button(name, action: choose) {
            Text(number).monospacedDigit().fontWeight(isChosen || isToday ? 650 : 400).foregroundStyle(isChosen ? .white : isToday ? theme.accentText : isFree ? theme.secondary : theme.text)
                .frame(width: 34, height: 34).background(isChosen ? theme.accent : .clear, radius: 17).padding(.horizontal, 1)
        }
        .buttonStyle(.bare)
    }
}
