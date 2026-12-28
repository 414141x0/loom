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

![Charts in the light and in the dark](Docs/Charts.png)

Things have a front that catches the light, an edge and a shadow, so that one sees what can be pressed. `Program.appearance` is `.light`, `.dark`, `.system`, or `.adaptive`, which is the light of the sky where you are, at this hour. The sky itself is a view like others (`Sky()`), for those who want to see it.

Glass is for what floats: menus, sheets, controls. On one level it runs together, and its pigments mix. Over something else it lets the light of both through, and frosts by itself where there is something to be read. Whatever comes together, the usual ink on it has a contrast of at least 4.5 to 1. Only placeholders and what is disabled are fainter.

![Drops that run together, sheets that lie on each other, and glass over a text](Docs/Glass.png)

Motion belongs to the renderer. It paints on a thread of its own, so what moves goes on moving while your program is busy.

![Backyard Birds, a sample app of Apple's, made with Loom](Docs/Birds.jpg)

[Examples/BackyardBirds](Examples/BackyardBirds) is a sample app of Apple's, made again with Loom: 900 lines, the same on the Mac and on an iPhone. It imports nothing but Loom, and without its window it is one of the programs that the audit builds as Embedded Swift.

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

- **Views** (`LoomViews`): written as in SwiftUI, with `@State`, `@Binding`, `@Shared` for models, stacks, `List`, `ForEach`, `Form`, controls, menus with submenus, pictures that can be painted over and mirrored, gauges, shapes and `Canvas`, `ViewThatFits`, `GeometryReader`, `TabView`, `NavigationStack`, `NavigationSplitView`, sheets, popovers, alerts, `.transition`, `.matched`, `.onChange`, `.after` and `.task`. What is below them can also be used directly, with less in between: `ui.column { ui in ui.text("…") }`.
- **Things to use**: `Table` with columns to sort and resize, `ReorderableStack`, `.swipeActions`, `Carousel`, `TokenField`, `SearchField`, `PathControl`, `SplitView`, `AvatarStack`.
- **Writing**: fields with spelling, suggestions, and a content type for what the system fills in; `SecureField`, whose text nobody else is told, agents included. On a phone, pages and sheets make room for the keyboard.
- **Choosing**: a `List` or a `Table` with a `selection` knows the shift and command keys, the arrows, copying, and gets to a name by its first letters. Texts in `.textSelection(.enabled)` can be chosen across elements.
- **Documents** (`LoomDocuments`): Markdown and conversations that are read and shown while they are being written, without a blink, and can be chosen and copied from end to end.
- **Waiting and staying**: `Draft` holds what a form changes until somebody saves, with an undo of its own. `@Stored("name")` is there again the next time.
- **Pulling and throwing**: a `Drag` knows its `velocity` and its `predictedTranslation`, where it would come to rest if it were let go now, and `room.nearest(to:from:among:)` says which place of several is nearest to that. What is let go glides on as fast as the finger was. A board of panels that can be thrown into any corner is 60 lines, *Anchors* in the gallery.
- **Answers**: `HoldButton` for what can't be taken back, `AsyncButton` that says how it went, `Outbox` that shows a change before the server has it and takes it back if it says no, `.toasts`, `.reaction` to shake, pulse or bounce.
- **Charts** (`LoomCharts`): bars, lines, areas, dots, limits, parts of a whole, sparklines. The numbers can be pointed at, heard, read by agents, and shown as a table.
- **Films and sound** (`LoomMedia`): `VideoPlayer(player)` with its controls, captions, languages, speeds from a quarter to four times, and a `Player` for sound alone. H.264, H.265, AAC, MP3, FLAC and more are decoded here, on several cores, without a framework of the system.
- **Symbols**: strokes of any size and weight that draw themselves and turn into each other. They are a package of their own, `swift-symbols`.
- **Values**: `Cell`, `Rule`, `Edit`, and undo that knows who did what. Several windows can show the same cells.
- **Languages**: text in every script, interfaces from right to left, numbers as they are written there, texts in several languages with their plurals.
- **While you work on it**: `loom run Gallery` builds a program again when its sources change, and lets it go on at the same page, with what was typed and how far it was scrolled. `loom gallery why` tells what was made again, and because of which value. `loom gallery picture a.png` shows what can be seen.
- **Everybody else**: VoiceOver, agents and tests read the same outline and send the same commands.

[Docs/Design.md](Docs/Design.md) says how it works and why. Each module has a page of its own that Xcode shows with *Build Documentation*.

Everything but the windows is Embedded Swift: views, charts, layout, text, light, films, agents, files and sockets. A program with views in it has 8 to 10 MB, with the readers for all formats of photos and films in it, and needs nothing but libSystem and the C++ library that Swift's task groups stand on, and AudioToolbox to be heard. `loom` has 240 KB and needs libSystem alone. There is no unsafe code in any of that, nor in what talks to AppKit, UIKit and Metal.

## Try it

Swift 6.4 and macOS 27.

    swift run -c release Gallery          # in another terminal: swift run -c release loom gallery look
    swift run -c release Notes            # a small program made of views
    cd Examples/BackyardBirds; swift run -c release
    swift run -c release LoomBench speed
    swift test
    Tools/audit.sh                        # all but the platform as Embedded Swift, without unsafe code, and three programs made of it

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
| 1,000 values change | 4.9 ms |
| All 10,000 change | 43 ms |
| A row moves to the front | 2.0 ms |
| Another width of the window | 2.4 ms |
| Nothing changes | 0.0001 ms |
| The same rows as views: one state changes, in a row in sight | 0.15 ms |
| …all of them change | 62 ms |
| …a row moves to the front | 8.6 ms, as the rows are `Hashable` |
| A list of 1,000,000 rows, first frame | 1.5 ms |
| …scrolling / a new page each frame | 0.02 / 0.7 ms, and 0.2 ms on the GPU |
| A page with a bit of everything, 2000 by 1800 pixels, on the GPU | 0.55 ms |
| …with frosted glass floating over it | 0.73 ms |
| 10,000 agents press a button each, in one frame | 58 ms |

At 120 frames a second the GPU stays at its lowest clock, by the counters of the chip (`Tools/gpuwatch.c`, with `LoomBench paced`), and rests in between. A window in which nothing happens draws no frames at all.

## Agents

Pointing is quicker than describing. *View › Leave a Note…* lets you click something and say what is wrong with it. `loom gallery notes` tells an agent what it is, where it is and what you said, and `done @12` takes the note away again.

Nobody gets in unless the program says `agents: .allowed`. Then programs of the same user can, through a socket in a folder that only this user can open. On iPhone and iPad, where programs can't reach each other's files, nobody can. What can't be undone (`isGrave: true`) has to be confirmed. A command with `seen 41` fails if its element has changed since epoch 41, so that nobody acts on what isn't there any more.

## What is missing

- **iPhone and iPad**: run in simulators, not yet on devices. Simulators can't read what is painted already, so glass on glass is only roughly right there. Keyboards that compose, as for Chinese and Japanese, dictation and what the system fills in are written for there and on the Mac, but haven't been tried by hand. Vision Pro: compiled earlier, never run.
- **Views**: no `withAnimation`, as only what says `.animation()` or `.transition()` moves; no preferences, no gestures of several fingers. Photos can be PNG, JPEG, HEIC, WebP, TIFF, GIF, BMP and some older ones, but don't move, and there is no AVIF. Films are read whole into memory, come from files and not from the net, and there is no picture in picture. What is brighter than white in them is brought down to what a screen without HDR shows. A view with several views in its body is a column, also in a row.
- **`loom run`**: on the Mac only. The program is started again, which takes a second or more. State comes back if its type is `Codable` or `CaseIterable`; what is in objects begins anew.
- **Between programs**: no drag and drop, no share sheet, no menus of the Dock.
- Glass splits off from its neighbour when it is new. When it is removed, it goes, or fades with a `.transition`, but doesn't flow back.
- No more than three pictures of what is behind floating glass in a frame. With more levels than that, the uppermost ones don't frost.
- VoiceOver gets all it needs, but nobody has gone through a program with it yet.
- A comment over many lines is only coloured in the first few of them, in the code of a document.
- Fields are for forms and notes. A long document in one lays out all of its glyphs.
- In Embedded Swift there are no key paths. A `Part` says once where something is, and then it is `$user[.name]` there as well.
- While the program keeps the main thread busy, what moves goes on, but nothing answers: a click waits until it is done.

`LoomApple` uses AppKit and UIKit for what only they can do: windows, events, input methods and accessibility. They draw nothing. SwiftUI isn't used at all.

MIT.
