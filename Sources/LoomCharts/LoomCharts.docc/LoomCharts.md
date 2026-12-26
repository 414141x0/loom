# ``LoomCharts``

Values as pictures that can be pointed at, heard and read.

## Overview

```swift
Chart("Steps", week, x: { $0.name }) {
    Bars("Steps") { $0.steps }
    Line("Usual") { $0.usual }
    Limit("Goal", at: 8_000)
}
.summary("Four days above the goal, and Saturday was the best.")
```

Colours, round numbers at the side, a legend where it is needed, the numbers under the pointer and a table of all of them come by themselves.
From right to left, the chart is mirrored, and its numbers aren't.

Take bars to compare, a line for what goes on in time, and ``Shares`` for the parts of a whole. Give values that differ in kind a chart each.

## Topics

### Charts
- ``Chart``
- ``Sparkline``
- ``Shares``

### Marks
- ``Bars``
- ``Line``
- ``Area``
- ``Dots``
- ``Limit``
