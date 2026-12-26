# ``LoomLayout``

A tree of boxes, laid out in four sweeps, of which only what has changed is done again.

## Overview

Widths are settled before heights, so that a text knows how wide it is before anybody asks how high:

```swift
var boxes = Boxes()
let row = boxes.make(style), text = boxes.make()
boxes.insert(text, into: row)
boxes.setWidths(text, least: 40, natural: 200)

boxes.solveWidths(of: row, width: 320)
for i in boxes.measures { boxes.setHeight(i, height(of: i, width: boxes[i].size.x)) }
boxes.solveHeights(of: row, height: nil)
```

No box is asked twice, so nested boxes don't take longer than flat ones.

## Topics

### Boxes
- ``Boxes``

### What a box asks for
- ``BoxStyle``
- ``Length``
- ``Arrangement``
- ``Alignment``
- ``Edges``
