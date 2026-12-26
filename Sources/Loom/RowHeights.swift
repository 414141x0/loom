// Loom/RowHeights.swift
// How high the rows of a list are, of which there can be millions.

/// How high rows are, and where. Sums of blocks make both quick to find.
struct RowHeights {
    private(set) var count = 0
    private(set) var estimate: Float = 0
    /// Empty while all rows are as high as was guessed.
    private var heights: [Float] = [], sums: [Double] = []
    private static let block = 256

    subscript(i: Int) -> Float {
        get { heights.isEmpty ? estimate : heights[i] }
        set {
            if self[i] == newValue { return }
            if heights.isEmpty { heights = Array(repeating: estimate, count: count); sum() }
            sums[i / Self.block] += Double(newValue) - Double(heights[i])
            heights[i] = newValue
        }
    }
    mutating func reset(_ count: Int, estimate: Float) {
        if count == self.count, estimate == self.estimate { return }
        if !heights.isEmpty {
            if count < heights.count { heights.removeLast(heights.count &- count) }
            else { heights.append(contentsOf: repeatElement(estimate, count: count &- heights.count)) }
            sum()
        }
        self.count = count; self.estimate = estimate
    }
    /// Rows were added at the front, or taken away there. The number of rows is already the new one.
    /// - Returns: How much farther down the others are.
    mutating func shift(by n: Int) -> Double {
        if heights.isEmpty { return Double(n) * Double(estimate) }
        let new = repeatElement(estimate, count: min(abs(n), count))
        if n > 0 {
            heights.insert(contentsOf: new, at: 0); heights.removeLast(new.count)
            sum()
            return Double(estimate) * Double(new.count)
        }
        let gone = heights[..<new.count].reduce(0) { $0 + Double($1) }
        heights.removeFirst(new.count); heights.append(contentsOf: new)
        sum()
        return -gone
    }
    private mutating func sum() {
        sums = stride(from: 0, to: heights.count, by: Self.block).map { i in
            heights[i..<min(i &+ Self.block, heights.count)].reduce(0) { $0 + Double($1) }
        }
    }

    var total: Double { heights.isEmpty ? Double(estimate) * Double(count) : sums.reduce(0, +) }
    /// Where a row begins.
    func top(_ i: Int) -> Double {
        if heights.isEmpty { return Double(estimate) * Double(i) }
        let b = i / Self.block
        return heights[b &* Self.block..<i].reduce(sums[..<b].reduce(0, +)) { $0 + Double($1) }
    }
    /// The row at a height.
    func row(at y: Double) -> Int {
        if count == 0 { return 0 }
        if heights.isEmpty { return min(max(Int(y / Double(max(estimate, 1))), 0), count &- 1) }
        var at = 0.0, b = 0
        while b < sums.count &- 1, at + sums[b] <= y { at += sums[b]; b &+= 1 }
        var i = b &* Self.block
        while i < count &- 1, at + Double(heights[i]) <= y { at += Double(heights[i]); i &+= 1 }
        return i
    }
    /// The rows between two heights.
    func rows(from a: Double, to b: Double) -> Range<Int> { count == 0 ? 0..<0 : row(at: a)..<min(row(at: b) &+ 1, count) }
}
