// GalleryPages/ChartsPage.swift
// Values as pictures.

import CurveKit
import LocaleKit
import Loom
import LoomCharts
import LoomViews

private struct Weekday { let name: String, steps: Double, usual: Double }
private let week = zip(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], [6_420, 9_310, 7_150, 11_840, 8_020, 13_270, 4_960]).map { Weekday(name: $0, steps: $1, usual: $1 * 0.4 + 4_600) }
private struct Month { let name: String, sun: Double, wind: Double, water: Double, change: Double }
private let year = [("Jan", 1.2, 6.1, 3.2, -1.4), ("Feb", 2.0, 5.4, 3.0, -0.6), ("Mar", 3.6, 4.9, 3.4, 0.8), ("Apr", 5.1, 3.8, 4.1, 2.1), ("May", 6.4, 3.1, 4.6, 1.7), ("Jun", 7.0, 2.6, 4.2, -0.4)].map { Month(name: $0, sun: $1, wind: $2, water: $3, change: $4) }
/// A day of temperatures, one a minute.
private let day = (0..<1440).map { m in
    let h = Double(m) / 60, up = 1 - (h - 15) * (h - 15) / 90
    return (hour: h, inside: 20.5 + 0.9 * max(up, -1), outside: 9 + 7 * max(up, -0.7) + Double((m * 7919) % 97) / 97 * 0.2)
}

/// The height of a river, each day of ten months.
private let river = (0..<300).map { i -> (day: Day, height: Double) in
    let slow = 0.9 * wave(Double(i) / 162), quick = 0.25 * wave(Double(i) / 19)
    return (day: Day(2026, 3, 1) + i, height: 2.1 + slow + quick)
}
/// A curve like a sine, with a period of 1.
private func wave(_ x: Double) -> Double { let t = x - x.rounded(.down), u = t < 0.5 ? t * 2 : t * 2 - 1; return (t < 0.5 ? 4 : -4) * u * (1 - u) }

struct ChartsPage: View {
    @State private var goal = 8_000.0
    var body: some View {
        Sheet("Charts", "Point at something to know it exactly. The list at the corner shows the numbers.") {
            Section {
                Chart("Steps", week, x: { $0.name }) { Bars("Steps") { $0.steps }; Line("Usual") { $0.usual }.interpolationMethod(.monotone); Limit("Goal", at: goal) }
                    .summary("Four days above the goal, and Saturday was the best.").frame(height: 300)
                HStack(spacing: 12) { Text("Goal").secondary(); Slider("Goal", value: $goal, in: 4_000...14_000) }
            }
            Section {
                Chart("Temperature", day, at: { $0.hour }, label: { "\(Int($0)):\($0 * 60 - Double(Int($0)) * 60 < 9.5 ? "0" : "")\(Int($0 * 60) % 60)" }) { Area("Inside") { $0.inside }; Line("Outside") { $0.outside } }
                    .format { "\(Int($0.rounded()))°" }.frame(height: 270)
            }
            Section { Chart("Height of the river", river, day: { $0.day }) { Area("Height") { $0.height } }.format { "\(($0 * 10).rounded() / 10) m" }.frame(height: 230) }
            Section { Chart("Power by source, in TWh", year, x: { $0.name }) { Bars("Sun") { $0.sun }; Bars("Wind") { $0.wind }; Bars("Water") { $0.water } }.stacked().frame(height: 270) }
            Section { Chart("Change to the year before", year, x: { $0.name }) { Bars("Change") { $0.change } }.format { "\($0 > 0 ? "+" : $0 < 0 ? "−" : "")\(abs($0)) %" }.frame(height: 230) }
            Section { Shares("Storage", [("Photos", 48.2), ("Apps", 31), ("Music", 9.6), ("Free", 39.2)]) { "\(Int($0.rounded())) GB" } }
            Section {
                HStack { Text("Visitors today"); Spacer(); Sparkline("Visitors in the last days", [3, 5, 4, 7, 6, 9, 11, 10, 14]); Text("1,284").fontWeight(600).monospacedDigit() }
            }
        }
    }
}
