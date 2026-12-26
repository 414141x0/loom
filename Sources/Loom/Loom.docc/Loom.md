# ``Loom``

A tree of elements that is laid out, painted, read out and used by agents, all from the same nodes.

## Overview

An element is a call. Nothing is built and nothing compared: calls find the elements they have made before.

```swift
let count = Cell(0)
var ui = UI(fonts: fonts) { ui in
    ui.column(.gap(8)) { ui in
        ui.text("\(ui[count])")
        ui.button("Add") { edit in edit[count] += 1 }
    }
}
ui.update(width: 500, height: 400, scale: 2, time: 0)
```

``UI/update(width:height:scale:time:)`` brings everything up to date and says whether there is something else to show. What there is to show is in
``UI/display``, and what there is to tell in ``UI/outline()``. Neither needs a window, a GPU or a platform.

`LoomViews` is a layer on top that is written like SwiftUI.

## Topics

### An interface
- ``UI``
- ``NodeID``
- ``Role``

### How it looks
- ``Style``
- ``Color``
- ``Glass``
- ``TextLook``
- ``Spring``

### Who uses it
- ``Outline``
- ``RowSelection``
- ``RichText``
- ``Command``
- ``PointerPhase``
- ``Key``

### For renderers
- ``DisplayList``
- ``Instance``
- ``Viewport``
