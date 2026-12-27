// LoomCharts/Marks.swift
// What values are drawn as.

public import CurveKit
public import Loom

/// A kind of mark, and which value of a row it shows.
public protocol ChartMark<Row> {
    associatedtype Row
    var mark: Mark<Row> { get }
}
/// What a ``Chart`` knows of a mark.
public struct Mark<Row> {
    enum Kind { case bars, line, area, dots, limit(Double) }
    let kind: Kind, name: String, value: (Row) -> Double?
    var color: Color?, style = CurveStyle.straight
    var isLimit: Bool { if case .limit = kind { true } else { false } }
}

/// Bars from 0. The eye compares their lengths, which is what it is best at.
public struct Bars<Row>: ChartMark {
    public var mark: Mark<Row>
    /// - Parameter value: The value of a row, or `nil` if it has none.
    public init(_ name: String, value: @escaping (Row) -> Double?) { mark = Mark(kind: .bars, name: name, value: value) }
}
/// A line, for what goes on between the rows as well, such as a temperature. Where there is no value, it is interrupted.
public struct Line<Row>: ChartMark {
    public var mark: Mark<Row>
    public init(_ name: String, value: @escaping (Row) -> Double?) { mark = Mark(kind: .line, name: name, value: value) }
}
/// A line with everything down to 0 below it, for amounts.
public struct Area<Row>: ChartMark {
    public var mark: Mark<Row>
    public init(_ name: String, value: @escaping (Row) -> Double?) { mark = Mark(kind: .area, name: name, value: value) }
}
/// A dot for each row, for values that have nothing to do with those beside them.
public struct Dots<Row>: ChartMark {
    public var mark: Mark<Row>
    public init(_ name: String, value: @escaping (Row) -> Double?) { mark = Mark(kind: .dots, name: name, value: value) }
}
/// A value to compare the others to: a goal, a limit, an average.
public struct Limit<Row>: ChartMark {
    public var mark: Mark<Row>
    public init(_ name: String, at value: Double) { mark = Mark(kind: .limit(value), name: name) { _ in nil } }
}
extension ChartMark {
    /// Gives it a colour of its own, where the colour says something. Otherwise prefer those that the chart gives: they can be told apart
    /// by everyone.
    public func color(_ c: Color) -> some ChartMark<Row> { var m = mark; m.color = c; return Coloured(mark: m) }
}
extension ChartMark {
    /// How a line or an area gets from one value to the next. If nothing is said, it goes straight, which claims least.
    ///
    /// Take ``CurveStyle/monotone`` for what changes evenly, such as a temperature: it never goes higher or lower than the values on both sides.
    public func interpolationMethod(_ s: CurveStyle) -> some ChartMark<Row> { var m = mark; m.style = s; return Coloured(mark: m) }
}
struct Coloured<Row>: ChartMark { var mark: Mark<Row> }

@resultBuilder public enum ChartBuilder<Row> {
    public static func buildExpression(_ m: some ChartMark<Row>) -> [Mark<Row>] { [m.mark] }
    public static func buildBlock(_ m: [Mark<Row>]...) -> [Mark<Row>] { m.flatMap { $0 } }
    public static func buildOptional(_ m: [Mark<Row>]?) -> [Mark<Row>] { m ?? [] }
    public static func buildEither(first: [Mark<Row>]) -> [Mark<Row>] { first }
    public static func buildEither(second: [Mark<Row>]) -> [Mark<Row>] { second }
    public static func buildArray(_ m: [[Mark<Row>]]) -> [Mark<Row>] { m.flatMap { $0 } }
}

/// Colours that can be told apart by those who see fewer of them, in this order. They are other ones in the dark.
///
/// There are eight. Who needs more has too much in one chart: show the largest, and the rest together.
public enum Palette {
    private static let light: [UInt32] = [0x2F6FED, 0xF47230, 0x00B894, 0xF2A600, 0xEE7FAC, 0x008A17, 0x6A4CE2, 0xEC4647]
    private static let dark: [UInt32] = [0x4A86F2, 0xE76624, 0x00A888, 0xD28E05, 0xE24D8B, 0x0AAC23, 0x9887EF, 0xEB6263]
    public static let count = 8
    /// - Parameter isDark: Whether the chart lies on something dark.
    public static func color(_ i: Int, isDark: Bool) -> Color { Color((isDark ? dark : light)[min(max(i, 0), count - 1)]) }
}
