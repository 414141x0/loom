// GalleryPages/ReadingPage.swift
// A conversation, in which answers come word by word.

import Loom
import LoomDocuments
import LoomViews

private let answer = """
Rounded corners look right when they share **one center**. If a card has a radius of 20 and its picture is 8 points away from the edge, the picture gets a radius of *12*:

```swift
/// The radius of something inside of something round.
func inner(_ outer: Float, gap: Float) -> Float {
    max(outer - gap, 2) // never quite sharp
}
```

A few numbers, so that nobody has to work them out:

| Card | Gap | Picture |
|:-----|----:|--------:|
| 28   | 12  | 16      |
| 20   | 8   | 12      |
| 12   | 10  | 2       |

What to look at:

1. Is the gap the same on all sides?
2. Does the shadow follow the corner?
   - It should, also when it is blurred.
   - A shadow with square corners is seen at once.
3. Then it is done.

> Details that nobody sees one by one are seen together.

More is in the [guidelines](https://developer.apple.com/design/), and `Style.radius(.concentric)` does it by itself.
"""

struct ReadingPage: View {
    @State private var talk = begin()
    @State private var question = ""
    @State private var isAnswering = false

    var body: some View {
        VStack(spacing: 0) {
            ConversationView(talk)
            HStack(spacing: 8) {
                TextField("Ask something", text: $question).onSubmit(ask)
                Button("Send", symbol: .arrowUp, action: ask).buttonStyle(.prominent).disabled(isAnswering)
            }
            .frame(maxWidth: 680).padding(12)
        }
    }
    private static func begin() -> Conversation {
        let c = Conversation()
        c.append("How do I choose the corner radius of a picture in a card?", isOwn: true)
        c.append(answer)
        return c
    }
    private func ask() {
        if isAnswering { return }
        talk.append(question.isEmpty ? "Say it again, please." : question, isOwn: true)
        question = ""; isAnswering = true
        let d = talk.append()
        Task.immediate {
            var words = answer[...]
            while !words.isEmpty {
                try? await Task.sleep(for: .milliseconds(16))
                d.append(String(words.prefix(5))); words = words.dropFirst(5)
            }
            d.finish(); isAnswering = false
        }
    }
}
