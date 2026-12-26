# ``LoomGPU``

One shader, and what goes to it.

## Overview

All of an interface is one draw. ``Renderer`` sends what has changed in a `DisplayList` and says what is to be drawn. It works with any
device of `swift-gpu`.

```swift
var renderer = try Renderer(&device)
let frame = try renderer.draw(&ui.display, width: 1600, height: 1200, with: &device)
```

## Topics

- ``Renderer``
