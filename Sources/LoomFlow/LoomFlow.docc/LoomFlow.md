# ``LoomFlow``

Values that others depend on, and changes to them that are seen all at once.

## Overview

```swift
let price = Cell(3.0), count = Cell(2)
let total = Rule { flow in flow[price] * Double(flow[count]) }

var flow = Flow()
flow[total]                                 // 6
flow.edit { edit in edit[count] = 5 }
flow[total]                                 // 15
```

Writing marks what may be out of date. Reading finds out whether it is. A rule that comes out as before stops the change there.

## Topics

### Values
- ``Cell``
- ``Rule``

### Parts of values
- ``Part``

### Changes
- ``Edit``
- ``Author``
- ``History``

### The graph
- ``Flow``
