# ``LoomSystem``

The clock, files, and lines of text between programs, on nothing but the C library.

## Overview

It has no unsafe code. The calls of the system are declared in a header that says how much each pointer points to and that it isn't kept, and with
that, Swift hands over spans.

```swift
var client = LineClient(path)
_ = client?.send("look")
while let line = client?.receive() { print(line) }
```

``LineServer`` answers any number of connections with a few threads. Each connection belongs to one of them, so that nothing about it is shared.

## Topics

### Time and place
- ``Clock``
- ``Zone``

### Files
- ``Files``
- ``Descriptor``
- ``Lines``

### Programs
- ``Process``
- ``Child``
- ``Meeting``
- ``LineClient``
- ``LineServer``
