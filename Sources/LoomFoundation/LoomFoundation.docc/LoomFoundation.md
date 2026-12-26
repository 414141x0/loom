# ``LoomFoundation``

What everything else is made of: storage that is addressed by number, identities, and a little text and mathematics.

## Overview

It isn't a replacement for Foundation. It has what a user interface needs, and each part is here because at least two modules use it.

A tree with links between its elements is kept in flat arrays, and a link is an `Int32`. ``Attached`` holds what only some elements have, such as
a text or a scroll position, close together and changeable in place:

```swift
var texts = Attached<Text>()
texts[node] = Text("Hello")
texts[node]?.color = .red
texts[node] = nil
```

## Topics

### Storage
- ``Slots``
- ``Attached``

### Telling things apart
- ``Identity``

### Text
- ``LineReader``
