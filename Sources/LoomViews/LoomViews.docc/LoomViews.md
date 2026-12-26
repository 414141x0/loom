# ``LoomViews``

Views with a body, state and bindings, written as in SwiftUI.

## Overview

```swift
struct Counter: View {
    @State private var count = 0
    var body: some View {
        HStack {
            Text("\(count)").font(.title)
            Button("Add") { count += 1 }
        }
        .padding()
        .glass()
    }
}
```

A view with a body runs again when something that its body has read changes, and only then. Views are thrown away once their elements are made:
there is no tree of them, and nothing is compared.

It works without a window too, also in Embedded Swift, where a `Part` takes the place of key paths: `$user[.name]` instead of
`$user.name`, and `ForEach(words, id: { $0 })` instead of `id: \.self`.

## Topics

### Views
- ``View``
- ``ViewBuilder``

### Values
- ``State``
- ``Binding``
- ``Shared``
- ``Draft``
- ``Stored``
- ``Storage``
- ``Environment``

### Arranging
- ``VStack``
- ``HStack``
- ``ZStack``
- ``Grid``
- ``Lanes``
- ``Flow``
- ``List``
- ``ForEach``
- ``ScrollView``
- ``GlassGroup``
- ``ViewThatFits``

### Controls
- ``Text``
- ``Link``
- ``Button``
- ``Toggle``
- ``Slider``
- ``TextField``
- ``SecureField``
- ``Gauge``
- ``Picker``
- ``SearchField``
- ``TokenField``
- ``PathControl``

### Collections
- ``Table``
- ``ReorderableStack``
- ``Carousel``
- ``AvatarStack``

### Answers
- ``HoldButton``
- ``AsyncButton``
- ``Outbox``
- ``Toast``
- ``DecodedText``

### Pages
- ``TabView``
- ``NavigationStack``
- ``NavigationSplitView``
- ``SplitView``
- ``Menu``
