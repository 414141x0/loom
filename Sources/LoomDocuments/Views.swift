// LoomDocuments/Views.swift
// The same, as views.

public import Loom
public import LoomViews

/// Shows a ``Document``, which can still be growing.
///
///     DocumentView(Document(readme))
public struct DocumentView: Primitive {
    let document: Document, look: DocumentLook
    public init(_ document: Document, look: DocumentLook = DocumentLook()) { self.document = document; self.look = look }
    public func _make(_ box: Box, _ ui: inout UI) { ui.apart(box) { [document, look] in $0.document(document, look) } }
}
/// Shows a ``Conversation``, at its end.
public struct ConversationView: Primitive {
    let conversation: Conversation, look: DocumentLook
    public init(_ conversation: Conversation, look: DocumentLook = DocumentLook()) { self.conversation = conversation; self.look = look }
    public func _make(_ box: Box, _ ui: inout UI) { ui.apart(box) { [conversation, look] in $0.conversation(conversation, look) } }
}
