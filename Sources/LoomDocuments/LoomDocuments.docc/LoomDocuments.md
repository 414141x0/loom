# ``LoomDocuments``

Texts in Markdown, and conversations, that may still be growing.

## Overview

```swift
let answer = conversation.append()
for await part in reply { answer.append(part) }
answer.finish()
```

Only the last block is read again when something is added, and only its row is made again. What is above stays as it is, what is half written is
shown as what it is going to be, and nothing blinks. A text can be chosen across paragraphs, code, tables and messages, also where rows don't exist
because they are out of sight, and is copied whole.

A ``ConversationView`` stays at its end until somebody scrolls up. Both views find out how high all of their rows are, a few with each frame, so the bar at
the side tells the truth.

## Topics

### What there is to read
- ``Document``
- ``Block``
- ``Conversation``

### Showing it
- ``DocumentView``
- ``ConversationView``
- ``DocumentLook``
