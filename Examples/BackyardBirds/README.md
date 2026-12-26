# Backyard Birds

Apple's sample app of the same name, made with Loom instead of SwiftUI, SwiftData, StoreKit and WidgetKit.

    swift run -c release

- `Species.swift`: birds, plants and food, and their colours.
- `World.swift`: the backyards and who visits them, in memory.
- `Artwork.swift`: pictures that are put together from sheets and painted over, the light at a time of day, and five symbols.
- `Viewport.swift`: a look into a backyard, and the bird that comes flying.
- `Pages.swift`: everything else, for wide and narrow windows alike.

What is there: the backyards with search and suggestions, one backyard with its supplies and visitors, choosing food, the shop, birds, plants, the account and the pass.

It imports nothing but Loom, not even Foundation. `Tools/audit.sh` builds all but `main.swift` as Embedded Swift and walks through its pages.

What isn't: widgets, the app for the watch, and anything that is kept or paid for. Buying only counts up a number. The hummingbird doesn't beat its wings.

The pictures, the names and the texts are Apple's, see [LICENSE.txt](Sources/BackyardBirds/Art/LICENSE.txt). The code is under Loom's licence.
