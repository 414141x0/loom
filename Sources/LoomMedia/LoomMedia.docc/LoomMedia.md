# ``LoomMedia``

Films and sound, with a view that shows them.

## Overview

```swift
struct Lesson: View {
    @State private var player = Player(path: "lesson.mp4")
    var body: some View { VideoPlayer(player, label: "How to tie a knot").cornerRadius(18) }
}
```

A ``Player`` knows what it plays, how far it is, and does what it is told: ``Player/play()``, ``Player/seek(to:)``, ``Player/setSpeed(_:)``. Its values
are shared, so a view that reads one is made again when it changes. A ``VideoPlayer`` shows it, with buttons, a line of time, languages and
captions. Leave the buttons out with ``VideoPlayer/controls(_:)``, and put your own into its overlay. For a sound that nobody looks at, there is no need of a view.

Pictures are decoded on several cores, a few ahead of time, and painted by the thread that paints everything else when it is their turn. So a film goes on while
the program is busy. What is heard is the clock, and pictures follow it. Seeking shows the very picture of a time; while somebody pulls the line, it shows one nearby at once.

Film that is hidden costs nothing but its sound.

## Topics

- ``Player``
- ``VideoPlayer``
