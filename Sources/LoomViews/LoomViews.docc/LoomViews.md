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

It works without a window too, also in Embedded Swift, where only key paths are missing: `ForEach(words, id: { $0 })` instead of `id: \.self`.

## Topics

### Views
- ``View``
- ``ViewBuilder``

### Values
- ``State``
- ``Binding``
- ``Shared``
- ``Environment``

### Arranging
- ``VStack``
- ``HStack``
- ``ZStack``
- ``Grid``
- ``Flow``
- ``List``
- ``ForEach``
- ``ScrollView``
- ``GlassGroup``
- ``ViewThatFits``

### Controls
- ``Text``
- ``Button``
- ``Toggle``
- ``Slider``
- ``TextField``
- ``Picker``

### Pages
- ``TabView``
- ``NavigationStack``
- ``Menu``
