# ``LoomAgents``

An interface as lines of text, for programs that act for people.

## Overview

```swift
let answer = ui.answer("press @12", by: Author(rawValue: 1))
```

A ``Request`` is a line that was understood, or a mistake that says what is wrong. A ``Teller`` answers from an outline, which any number of threads
can share. Only what does something needs the interface itself.

## Topics

- ``Request``
- ``Teller``
