// LoomCharts/TimeTicks.swift

import LocaleKit

/// Days that are marked below a chart: where weeks, months or years begin, and never more than about six.
nonisolated struct TimeTicks {
    let all: [(day: Day, name: String)]

    init(_ from: Day, _ to: Day, _ locale: Locale, count: Int = 6) {
        let length = to - from, calendar = locale.calendar
        func first(_ d: Day, _ f: DateStyle) -> (Day, String) { (d, locale.text(d, f)) }
        if length <= count * 14 {
            let step = length <= count ? 1 : length <= count * 2 ? 2 : length <= count * 7 ? 7 : 14, f = DateFormatter(locale, .dateTime.day().month())
            var d = from
            if step >= 7 { while d.weekday != locale.firstWeekday { d = d + 1 } }
            all = stride(from: d.number, through: to.number, by: step).map { (Day(number: $0), f.text(Day(number: $0))) }
            return
        }
        // Months, quarters, halves and years. The name of a year stands where it begins.
        let months = length / 30, step = [1, 2, 3, 6].first { months <= count * $0 } ?? 12 * max(1, (months / 12 + count - 1) / count)
        let month = DateFormatter(locale, .dateTime.month()), year = DateFormatter(locale, .dateTime.year())
        var out: [(day: Day, name: String)] = [], d = calendar.day(from - (calendar.date(of: from).day - 1), adding: calendar.date(of: from).day == 1 ? 0 : 1)
        while d <= to {
            let x = calendar.date(of: d)
            if (x.month - 1) % min(step, 12) == 0, step <= 12 || x.evenYear % (step / 12) == 0 { out.append((d, x.month == 1 || step >= 12 ? year.text(d) : month.text(d))) }
            d = calendar.day(d, adding: 1)
        }
        all = out
    }
}
