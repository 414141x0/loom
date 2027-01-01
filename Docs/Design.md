# Design

Loom is one way to write a user interface for the Mac, iPhone, iPad and Vision Pro, for people and for programs that act for them. "Loom" is a working name.

## Whom it is for

Somebody wants to do something, and the interface is in between. All else follows from that. Apple's principles for design are the measure: purpose, agency, responsibility, familiarity, flexibility, simplicity, craft and delight. This is what they mean here:

| | |
|---|---|
| Purpose | Decoration is a view, and never part of the core. What has no use for anybody isn't there. |
| Agency | Everything can be stopped, undone or left. A motion can be caught on its way, and `Edit` knows how to go back. |
| Responsibility | What can't be taken back has to be held or confirmed, by people as by agents. Nobody gets in from outside unless the program says so. |
| Familiarity | Controls are where they are on the platform, and are called what SwiftUI calls them. |
| Flexibility | A layout asks how much room there is, not what device it is on. Every script, both directions, less motion, a keyboard, a voice. |
| Simplicity | A short program looks right. What it doesn't say is chosen well, and can be said later. |
| Craft | Corners are one family (8, 14, 22) and concentric when one is in another, bars reach the edges of the window, digits don't jump, a submenu stays open while the pointer is on its way to it. |
| Delight | It comes last, from all of the above, and is brief. |

**A touch of the physical.** Flat pages make people guess what can be pressed. Here a button has a front, an edge that catches light, and a shadow, and it goes down under the finger. All of it follows from one light and from how high a thing lies, so it always fits together. There are no pictures of leather.

**No dead edges.** A bar at the edge of a window goes up to it. The strip under a tab bar, where the system draws its own line, belongs to the tabs: who presses there means the one above. A sidebar is a part of the window, and what floats is only what goes away again.

**It always answers.** A press is seen in the next frame. After that:

| When | Then |
|---|---|
| it will surely work | show it as done, and take it back with a shake if not (`Outbox`) |
| it takes a while | the button itself says so, and how it went (`AsyncButton`) |
| it can't be taken back | hold it for two seconds; let go and it empties (`HoldButton`) |
| something new comes from outside | a toast that waits as long as the pointer is on it |
| it is wrong | shake it, and say in words what is wrong |

**For people and agents together.** An agent sees what people see and can do what they can, no more. What it did is undone like everything else, and it is known who it was. If something has changed since an agent looked, its command is refused, and it is told so instead of guessing.

## One tree, five readers

There is one tree of elements. Data flow, layout, drawing, accessibility and agents all read the same nodes. Nothing is described twice, so what an agent sees can't differ from what is on the screen.

    state ──► parts ──► tree ──► boxes ──► instances ──► one draw
                         │
                         └──► outline ──► VoiceOver, agents, tests

Each arrow is an incremental computation. What it costs is measured in what has changed, not in what there is.

| Step | What has changed | Cost |
|---|---|---|
| State to parts | cells that were written, unless the value is the same | edges to who has read them |
| Parts to tree | parts that read one of these | elements in these parts |
| Tree to boxes | boxes with other content or style, up to where sizes are as before | their siblings and ancestors |
| Boxes to instances | what looks different or has moved | copies, without asking the text again |
| Instances to the GPU | the range that was touched | bytes |

## Written like immediate mode, kept like retained mode

An element is a call, not a value:

    ui.column(.gap(8)) { ui in
        ui.text("\(ui[count])")
        if ui[count] > 9 { ui.text("That's a lot") }
        ui.button("Add") { edit in edit[count] += 1 }
    }

- `if`, `for`, `guard` and functions are those of Swift. Views with a body are a layer on top, see below.
- An element is known by where it is called (line and column), and in loops also by an `id`. An `if` that comes true doesn't give the elements after it another identity.
- Calls go along the children there are, with a cursor. Where nothing was added or removed, finding a node is one comparison. There is no tree to build and none to compare.
- A `part` is what runs again by itself. It remembers which cells it has read.

## Views

`LoomViews` is written as SwiftUI is, and does something else. A `View` makes calls like the ones above: its body is asked for, its elements are made or found, and the value is thrown away. No tree of views is kept, and none is compared.

- Each view with a body is a part. What its body reads is noted, so a change runs that body and no other. A view that is `Hashable` and the same as before is skipped when what is around it runs. State is never a difference, and a binding only if it leads elsewhere.
- `@State` is a cell that is kept at the view's element, and is known there by the line and column of its declaration. It looks for its cell when the body reads it for the first time. Nothing has to go through the properties of a view, so there is no reflection.
- A tab, or a page under another one, stays as it is while it isn't shown. It has its state, and is neither laid out, painted nor told to anybody.
- What is written in an action is one edit. It is seen at once and undone at once.
- Modifiers share one element as long as they fit into it: `.padding().glass()` is one box, `.glass().padding()` two.
- Whether something wants all the room is handed up as far as needed, without running anybody.

## Light

There is one light. `Lighting` says what things lie on, how much light comes from everywhere, what colour the lamp is and where it is. From these follow glass, edges, shadows and ink. There is one for the light and one for the dark, drawn with the same care, and one that is made from the sky.

`Appearance` chooses: light, dark, what the system says, or adaptive. *Adaptive* is the light of the sky at this moment. The place is that of the time zone's city, so nobody is asked for permission. From the sun's height, a model of the atmosphere (air, haze and ozone, in eight bands of wavelength) gives the colours of the sky and the light that lies on things. What things lie on has a little of that colour, as a white wall has in the evening. A minute later it is another one, for which no element is made again.

The sky itself isn't behind anything. It is a view, `Sky`, and stands for how views are made: whoever wants something under everything puts it there.

How bright it may be behind texts is held where ink can be read: in the light it is never darker than 0.40, in the dark never brighter than 0.104.

From one light to the other, the new one grows out of the place that was pressed, in a circle. The old picture is painted once more and kept until it is covered. Who prefers less motion doesn't get that.

**Glass is a pigment.** It has an absorption for each band and a scattering. From these follows what a sheet lets through and what it throws back (Kubelka and Munk, 1931):

    seen = passes · behind + returns · ambient

- *One over the other*: the light goes through both. Cyan on yellow is green, since only green gets through.
- *On one level* (`merges`, `GlassGroup`): pieces that are near are one body. How near each is says at once where the common edge is, which way it faces, and how much of whose pigment is there. Pigments are mixed before the light is, so blue and yellow make green, and not grey. To split and to merge takes no animation: it follows from where things are.
- *In the dark*, a colour that only throws back what little light there is turns to mud: yellow becomes olive. So coloured glass is lit from behind there, like a church window seen from outside, the more colour it has.
- *Eight bands* are enough: against 38, mixtures are off by 0.26 on average (OKLab, times 100), layers by 0.19. Mixing red, green and blue directly is off by 10.

**Frost.** Glass that lies on the page reads what is behind it from the tile that is being painted. That costs no copy. Only glass that floats over something with edges looks at a picture of what is behind, a quarter as wide and high and blurred. The picture also holds the mean of the squared brightness, which tells how busy it is there. The busier, the milkier the glass.

**Contrast.** Every pixel of glass goes through a last step that holds it to the limits above, so ink on it is always readable. It is tested with random glass over black and white texts, at eleven heights of the sun, against 4.5 to 1 for the faintest ink there is.

**Corners.** They are those of Apple's devices: the bend begins gently, before the arc does, and is spread over one and a half times the radius. The shader measures the distance to that very curve.

**Edges.** They catch light on the side of the sun and lose it on the other. The shadow falls away from the sun, and has some of the glass's colour.

## State

`Cell` is a value that others depend on, `Rule` one that is computed from others. Writes go through an `Edit`: all of a change is seen at once, by everybody. An edit knows who made it, and can be undone.

Any number of windows can read a cell. Each has a graph of its own; a change that is made in one is put into the mailbox of the others.

Writing marks what may be out of date. Reading finds out whether it is: a rule with the same result as before stops the change there.

## Layout

Four sweeps over the tree, always: how wide things want to be (up), how wide they are (down), how high they want to be (up), how high and where they are (down). No element is asked twice, so nested stacks don't take longer than flat ones. There are no equations to solve. Rooms are shared by *levelling*: the largest give way first, and the smallest grow first.

Each box keeps a list of the children in which something has changed. A sweep follows these lists, so one row among 10,000 is found without looking at the others, and the list ends where a size comes out as before.

A choice between layouts (`first`, `ViewThatFits`) is made in the second sweep: the first alternative whose natural width fits is taken, or else the last. Solvers for such either-or constraints search, since anything may depend on anything there. Here a choice depends only on a width that is known by then, so there is nothing to search. All alternatives are there; going from one to another makes no element.

Children of different heights can be put in *lanes*, each under the one that ends first. If several end within a fifth of a column of each other, the first of them is taken: that nobody has to jump around while reading is worth more than a few points.

What is laid out goes by the room there is: `ui.isNarrow` says whether there is room for only one thing at a time. No program has to ask for the platform.

Texts are measured in one batch between the second and the third sweep.

A keyboard on the screen is an edge that has moved. Pages end above it, sheets rise with it, tabs give their room away, and the field one writes in is scrolled into sight. No program has to do anything for that.

## Drawing

Everything is an instance of 32 bytes, in the order in which it is painted, and all of it is one draw. Apple's GPUs sort triangles into tiles and keep a tile's pixels on the chip; one pass with no switches of state is what suits them. Shaders blend by themselves, as they can read what is there.

The shader is written in Swift, with [swift-shaders](https://github.com/414141x0/swift-shaders). What it gets is a struct that both sides share, so a field that moved can't be read in its old place, and no index leads out of an array. Glass, light and symbols are functions in files of their own, and the variant for simulators is the same function, called with another argument.

An instance is in a *space*: an offset, a scale, an opacity and a clip, in a table of its own. To scroll or to animate is to write 48 bytes. The instances stay as they are.

Instances are kept from frame to frame. A node knows which are its own, relative to its parent, so that a part of the list can be copied or moved without visiting the nodes in it.

Places in a space have 16 bits. What scrolls far is counted from another corner before they run out, and rows of a list from a box that is near them, so that the millionth row is as sharp as the first.

Photos and drawings are in the atlas too, on pages of their own. A photo is kept in the size nearest to the one it is shown in, a drawing as a list of strokes, so that one that is the same as before isn't painted again. Boxes, circles and capsules need no picture: the shader knows their shape.

Glyphs are found in an atlas by the address of its textures. Devices that have no such addresses, which are the simulators, bind them one by one. They can't read what is painted either: there, glass at rest takes what everything lies on.

## Motion

A motion is a function of time: a spring that began somewhere with some speed. Springs are given by how long they seem to take and how much they bounce, with the same results as Apple's. A frame that is late shows where things are by then, and nothing is simulated step by step. Without anything to do there are no frames.

There are four kinds, and each says something:

- `.animation`: the same thing is somewhere else now.
- `.transition`: it is new, or it goes. A menu grows out of what was pressed.
- `.matched`: this page is that card.
- `.reaction`: it has heard you, or it says no.

What is used a hundred times a day doesn't move at all: a menu is there at once, and only fades when it goes. While the battery is being saved, it is as if less motion were asked for.

They are short, can be interrupted, and become fades or nothing for those who prefer less motion.

What happens after a while (`.after`, help under the pointer, toasts) goes by the time that `update` is given. `nextMoment` says when that will be. So a test of four seconds takes none.

## Who draws

The program draws its own window, into one layer. The system's window server puts that on the screen with the others.

The interface is made on the main thread, and painted on another. What is new in it goes into a letterbox: the instances that have changed, the table of spaces, and the motions. The painter takes it out before its next frame. As motions are functions of time, it needs nothing else to go on, so everything keeps moving while the program is busy. It is only awake while something moves.

Neither waits for the other. The one exception is a window whose size is being pulled: there, picture and size have to be seen together, so the frame is painted at once.

What the painter can't do is answer. A click waits for the main thread, as it is the program that knows what it means.

## Films

A film is an element like a picture, and what it shows is on a `Reel`: a few pictures, each with the time at which it is seen, and a clock. The painter asks the reel before each frame which picture's turn it is, so a film goes on while the program is busy, and is never made again as a view.

Its pictures stay as they were coded, a plane for how bright and one or two for the colour, and go to the GPU without a copy in between. The shader makes colours of them, with the film's own matrix and curve, and brings films in HDR down to what the screen shows.

Decoding belongs to neither thread. As many pictures are made at once as it takes to be twice as fast as the film. Sound is written into a ring from which the loudspeaker's thread takes it without waiting for anybody. Which sample is heard now is what the clock of the reel is set by. When a window is hidden, nobody asks the reel any more, and decoding stops by itself.

## What it stands on

Of others, only what the system alone can do: windows, events, input methods and accessibility (AppKit, UIKit), the GPU (Metal), and the layer that is shown (QuartzCore). Text, pictures, paths, layout, drawing, light and data flow are our own.

Network and Dispatch aren't used. Foundation is used by the measurements, by `loom run` to keep the `Codable` state of a program while it is built again, and by what AppKit and UIKit give and take; no program made with Loom needs to import it. The clock, the time zone, files and the socket for agents are calls of the C library. In Swift, those would need unsafe pointers. So they are declared in a header, `CLoomSystem`, in which each pointer says how many bytes it points to and that nobody keeps it. With that, the compiler lets Swift call them with spans, and checks the bounds.

The socket is served by a few threads. Each has a queue of the kernel (`kqueue`) in which it waits, and connections of its own, so nothing about a connection is shared or locked. An answer is made on the thread of who asked: the thread is given the immutable outline and the question, and not the text.

## Agents

An outline is an immutable picture of the tree at an epoch. All who read share it, on any thread, without a lock on the interface. Each node knows the epoch in which it or something in it last changed: "what is new since 41?" costs as much as the answer is long.

Commands name a node and an action. They are put in one order, and applied together in a frame. A command may say up to which epoch its sender has read; it is refused if the node has changed since. What can't be taken back asks for a confirmation.

An outline discloses step by step: windows, then what is in them, then more of that. A list with a million rows tells how many there are, and describes the ones asked for without showing them.

A note is pinned to an element by a person who points at it, or by an agent. It is a part of the outline, so it needs no words for where it is.

## Working on a program

Whatever is made again has read something that has changed. While somebody asks (`why`), an edit notes where it was made and which values it has written, and the graph knows who read them. So the answer names a line of the program, a value, and what was made because of it. Nothing is noted while nobody asks.

`loom run` builds a program again when its sources change. The old one writes down what its views know, by their place in the program, and the new one takes it from there. A place is where in the source a view is called, so lines that have moved are matched by what is declared near them. Replacing code in a program that runs would need the compiler's help and unsafe calls. Starting anew takes a second, and what is there is always what was written.

A drag knows what there was before it. When Escape is pressed, or the system takes the finger away, all it has changed is put back in one step (`Stretch`).

## Choosing

Texts are chosen in a *scope*: what is between two places, counted by row, text and byte. A place doesn't need its element. So the choice stays when rows go out of sight, and what is copied is made anew where it isn't there.

Rows of a list are chosen by the program, not by the list: it hears "only this one", "this one too" or "from here to there", and says which ones are. How that sounds on a keyboard, under a finger or from an agent is the same everywhere.

A finger scrolls first. It chooses a row when it lets go without having scrolled, and a text only after it has rested.

## Lists

Rows out of sight don't exist, so how high they are is a guess. With `.measuresRows`, a few are made with each frame in an interface that nobody sees, measured, and thrown away, until all heights are known. What is in sight doesn't move meanwhile. `.staysAtEnd` keeps the end in sight as long as it was.

## Documents

Markdown is read in blocks. What is added can only change the last one, or make new ones, so an answer of a thousand words costs no more per word than one of ten. What isn't finished is read as if it were: an open `**` is bold already, and the marks themselves are never seen.

## Charts

A chart is made of elements too. Bars are boxes that glide to their new height, lines are drawings, and each row is something that can be pointed at, heard and read by agents.

- The colours are eight, in a fixed order, and were checked for people who see fewer colours, for the light and for the dark. A series keeps its colour when others go.
- Bars begin at zero. There is one scale, never two.
- What there is to see is said in a sentence (`summary`), as most people read only that.
- A button shows the numbers as a table, so no chart depends on its colours.
- A line with more points than pixels keeps the highest and the lowest of each pixel.

## Modules

| | |
|---|---|
| `LoomFoundation` | storage addressed by number, identities, text and mathematics that several of the others need |
| `LoomFlow` | cells, rules, edits |
| `LoomLayout` | boxes |
| `LoomLight` | the sun, the sky, sheets of glass. Colours, spectra and pigments are in a package of their own, `swift-color` |
| `Loom` | elements, text, events, spaces, the outline |
| `LoomGPU` | the shader and what goes to it |
| `LoomAgents` | outlines and commands as text |
| `LoomViews` | views with a body, state and bindings, and what is made of them |
| `LoomCharts` | values as pictures |
| `LoomDocuments` | Markdown and conversations |
| `LoomMedia` | films and sound, and the view that shows them |
| `LoomSystem` | the clock, files, sockets, on the C library alone, and the way to the loudspeaker |
| `LoomApple` | windows, input, accessibility |

All but the last one are Embedded Swift, and none of them has unsafe code. What Swift can't call safely in AppKit, UIKit, Metal and Carbon is behind a header (`CLoomKit`), which says how long everything lives and how large it is.

`Loom` itself is in three layers, and each knows only the ones before it:

- `Tree`: the elements that there are, what they look like, and marks on what has changed. What only few elements have, such as a scroll position or the text of a field, is in a table of its own (`Attached`), as components are in a game.
- `DisplayList`: what of the tree can be seen, as instances. A renderer needs nothing else.
- `UI`: makes the tree from calls, and tells it what people and agents do.

## Embedded Swift

It leaves out what needs types at run time: reflection, key paths, casts to protocols.

Key paths are missed most. `Part` takes their place. It is one closure that says where something is, for reading and for writing:

    extension Part<User, String> { static var name: Self { Part { $0(&$1.name) } } }
    TextField("Name", text: $user[.name])

It changes the value where it is, without a copy. Two parts from the same line are the same, so that a binding to one is known again. Outside of Embedded Swift, `$user.name` works too.

Four things were in the way with Swift 6.4, and are solved in a way that is no worse outside of it:

- *The release hides `MainActor` there, and its library for tasks has no threads*: everything would run on one. `swift-executors` builds the module and its library once more with both, from the sources of the same release, and has executors of its own below them. So views belong to the main actor there as they do elsewhere, which the compiler checks in Swift 6 mode, and films are decoded on all cores.
- *Parameter packs can't be gone through* when a protocol's functions are called on their elements. Views in a body are pairs in pairs, of which there can be any number.
- *There are no task-local values*, by which a task finds the state of the view that has begun it. There, a `.task` can only use state that the body has read, too.
- *There is no `Mutex`* either. The same package brings one along, so the server for agents runs there too.

## No assembly

The time of the worst case (all of 10,000 values change) was looked at for loops that could be written by hand for the processor. There are none: about two thirds of it is counting references, copying and getting memory, most of it for paragraphs of text that are made anew, and the rest is spread over many small steps that go along links. What helps there is to keep memory and to change things in place.

## How it is tested

What is kept has to be as good as new. The main test makes random changes to an interface, and after each compares it with one that was made from nothing: every instance and every element of the outline. The same is done for layouts, for rules, for finding what is under the pointer, and for pixels from the GPU.

Everything else is said in the language of agents, without a window.

## What was tried otherwise

- *Constraints*: more general, and the time depends on how they are connected. What interfaces need can be said with rows, columns, grids and weights, in four sweeps. What can't be said here: that something lines up with something in another container, or that one is at least twice as wide as the other. The first takes a grid, the second a size.
- *Comparing trees of values*: needs an allocation or a type for each element, and a second tree. Here the calls are the comparison.
- *A copy of the screen behind each piece of glass*: is what makes glass expensive. Reading the tile gives the same for all that lies flat.
- *The sky behind everything*, instead of a light and a dark appearance: it was the first thing one saw, and it was in the way of what people had come for. It also took a choice from them. As one light of three, and as a view, it takes nothing from anybody.
- *Layout on the GPU*: a frame's worth of changes is a few boxes. Sending them there and waiting takes longer than doing them.
