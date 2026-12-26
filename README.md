# Loom

One way to write a user interface for the Mac, iPhone, iPad and Vision Pro, for people and for programs that act for them. "Loom" is a working name.

```swift
import LoomApple
import LoomViews

struct Counter: View {
    @State private var count = 0
    var body: some View {
        VStack(spacing: 12) {
            Text("\(count)").font(.title)
            Button("Add") { count += 1 }.buttonStyle(.prominent)
        }
        .padding(24)
        .glass()
    }
}

@main struct CounterApp: App {
    static let agents = Program.Agents.allowed
    var body: some Scene { WindowGroup("Counter", width: 400, height: 300) { Counter() } }
}
```

The same file runs on all four. There is nothing in it about a platform: a layout asks for `\.isNarrow`, not what device it is on.

![The same window from night to noon](Docs/Hours.png)

There is no light mode and no dark mode. Behind everything is the sky as it is now, where you are, and what lies on it is coloured glass. Glass on one level runs together, and its pigments mix. Glass over something else lets the light of both through, and frosts by itself where there is something to be read. Whatever comes together, the text on it has a contrast of at least 4.5 to 1, as long as it is in the ink of the hour. Only placeholders and what is disabled are fainter.

![Drops that run together, sheets that lie on each other, and glass over a text](Docs/Glass.png)

And from a terminal, while it runs:

```
$ loom counter look
epoch 2
@0 window
  @4 heading "0"
  @5 button "Add" [press]
$ loom counter press @5
done, epoch 3
$ loom counter changes 2
epoch 3
@4 heading "1"
```

## What is there

- **Views** (`LoomViews`): written as in SwiftUI, with `@State`, `@Binding`, `@Shared` for models, stacks, `List`, `ForEach`, `Form`, controls, menus, pictures, shapes and `Canvas`, `ViewThatFits`, `GeometryReader`, overlays, `TabView`, `NavigationStack`, sheets, alerts, `.onChange` and `.task`. What is below them can also be used directly, with less in between: `ui.column { ui in ui.text("…") }`.
- **Values**: `Cell`, `Rule`, `Edit`, and undo that knows who did what. Several windows can show the same cells.
- **Elements**: rows, columns, stacks, grids, flows, scrolling, lists of any length, text, fields, buttons, toggles, sliders, progress, popovers, commands. `part` is what runs again by itself.
- **Looks**: the sky, glass that merges, splits, stacks and frosts, colours, gradients, borders, shadows, clips, opacity, springs.
- **Languages**: text in every script, interfaces from right to left, texts in several languages with their plurals.
- **Everybody else**: VoiceOver, agents and tests read the same outline and send the same commands.

[Docs/Design.md](Docs/Design.md) says how it works and why. Each module has a page of its own that Xcode shows with *Build Documentation*.

Everything but the windows is Embedded Swift: views, layout, text, light, agents, files and sockets. A program with views in it is 4 MB and needs nothing but libSystem. So does `loom`, with 220 KB. There is no unsafe code in any of that.

## Try it

Swift 6.4 and macOS 27.

    swift run -c release Gallery          # in another terminal: swift run -c release loom gallery look
    swift run -c release Notes            # a small program made of views
    swift run -c release LoomBench speed
    swift test
    Tools/audit.sh                        # all but the platform as Embedded Swift, without unsafe code, and two programs made of it

A test needs no window and no device:

```swift
var ui = UI(fonts: fonts) { ui in … }
ui.update(width: 500, height: 400, scale: 2, time: 0)
let answer = ui.answer("press @3", by: Author(rawValue: 1))
```

## How fast it is

One core of an M4 Pro, `LoomBench speed`, middle of many runs. The first six are for a page of 10,000 rows that all exist, 60,000 elements.

| | |
|---|---|
| One value changes | 0.006 ms |
| 1,000 values change | 4.3 ms |
| All 10,000 change | 37 ms |
| A row moves to the front | 1.7 ms |
| Another width of the window | 2.7 ms |
| Nothing changes | 0.0002 ms |
| The same rows as views: one state changes, in a row in sight | 0.12 ms |
| …all of them change | 51 ms |
| …a row moves to the front | 4.7 ms, as the rows are `Hashable`; others are made again, which took 37 ms |
| A list of 1,000,000 rows, first frame | 1.5 ms |
| …scrolling / a new page each frame | 0.009 / 0.63 ms, and 0.4 ms on the GPU |
| A page full of glass, 2000 by 1800 pixels, on the GPU | 0.68 ms |
| …with frosted glass floating over it | 0.84 ms |
| Another minute of the day: sun, sky and light | 0.37 ms |
| 10,000 agents press a button each, in one frame | 53 ms |
| 10,000 agents look, search or press in the gallery, over 100 connections | 13 to 42 ms for all answers |
| …over 1,000 connections | 127 to 147 ms |
| `loom gallery find Done`, from the shell and back | 3 ms as Embedded Swift, 12 ms else |

What it costs in power, at 120 frames a second and 2000 by 1800 pixels, by the counters of the chip (`Tools/gpuwatch.c`, with `LoomBench paced`). Other programs were running, and took 320 to 420 mW by themselves.

| | GPU, all programs | Work in a frame |
|---|---|---|
| Sky | 570 mW | 1.7 ms |
| List that scrolls | 545 mW | 1.8 ms |
| A page full of glass | 627 mW | 4.0 ms, three quarters of it at the lowest clock |
| …with frosted glass floating over it | 850 mW | 3.9 ms |

The times are longer than those above because the GPU runs at 338 MHz here instead of 1,578: that is enough. A window in which nothing happens draws no frames at all.

## Agents

Nobody gets in unless the program says `agents: .allowed`. Then programs of the same user can, through a socket in a folder that only this user can open. On iPhone and iPad, where programs can't reach each other's files, nobody can. What can't be undone (`isGrave: true`) has to be confirmed. A command with `seen 41` fails if its element has changed since epoch 41, so that nobody acts on what isn't there any more.

## What is missing

- **iPhone and iPad**: run in simulators, not yet on devices. Simulators can't read what is painted already, so glass on glass is only roughly right there. Keyboards that compose, as for Chinese and Japanese, don't work there yet. On the Mac they are written for, but haven't been tried by hand. Vision Pro: compiles, and hasn't been run.
- **Views**: no `withAnimation`, as only what says `.moves()` glides and fades; no rotation or scaling, no fields for passwords, no links, no preferences, no gestures but dragging. Photos are PNG. A view with several views in its body is a column, also in a row.
- Glass splits off from its neighbour when it is new. When it is removed, it is gone at once. Ink changes at once too, twice a day.
- No more than three pictures of what is behind floating glass in a frame. With more levels than that, the uppermost ones don't frost.
- VoiceOver gets all it needs, but nobody has gone through a program with it yet.
- Tables with columns, and drag and drop.
- Fields are for forms and notes. A long document in one lays out all of its glyphs.
- In Embedded Swift, properties can't be named by key paths: it is `ForEach(words, id: { $0 })`, and `$user.part(id: "name", …)` instead of `$user.name`.
- Everything but the drawing is on one core. While the program itself keeps the main thread busy, nothing moves.

`LoomApple` uses AppKit and UIKit for what only they can do: windows, events, input methods and accessibility. They draw nothing. SwiftUI isn't used at all.

MIT.
