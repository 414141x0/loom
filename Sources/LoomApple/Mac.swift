// LoomApple/Mac.swift
// Windows, events, input methods and accessibility on a Mac. Nothing here decides what anything looks like.

#if canImport(AppKit)
import AppKit
import FontLayout
import Loom
import LoomFlow
import LoomLayout
import QuartzCore

extension Program {
    func main() -> Never {
        let a = NSApplication.shared
        a.setActivationPolicy(.regular)
        a.delegate = AppDelegate.shared
        a.mainMenu = Menus.main(name)
        a.run()
        exit(0)
    }

    func open(_ w: Window) {
        let v: HostView
        do { v = try HostView(w.body) } catch { fatalError("The GPU can't be used: \(error)") }
        let n = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w.width, height: w.height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        n.title = w.title
        n.isReleasedWhenClosed = false
        // The sky goes up to the edge. The title and its buttons are written on it.
        n.titlebarAppearsTransparent = true
        v.surface.shift = w.shift
        v.surface.turned = { [weak n] in n?.appearance = NSAppearance(named: $0 ? .aqua : .darkAqua) }
        n.contentView = v
        n.center()
        n.makeFirstResponder(v)
        n.makeKeyAndOrderFront(nil)
        let k = (AppDelegate.shared.windows.keys.max() ?? 0) + 1
        AppDelegate.shared.windows[k] = n
        hub?.surfaces[k] = (w.title, v.surface)
        v.surface.changed = { [weak self, weak v] in self?.hub?.changed(k); v?.outlineChanged() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    var windows: [Int: NSWindow] = [:]
    func applicationDidFinishLaunching(_ n: Notification) { Program.shared?.begin(); NSApplication.shared.activate() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { Program.shared?.hub?.stop() }
}

/// The menus every program has, and one with the commands of its interface.
final class Menus: NSObject, NSMenuDelegate {
    static let shared = Menus()

    static func main(_ name: String) -> NSMenu {
        let all = NSMenu()
        func menu(_ title: String, _ items: [(String, String, String)]) -> NSMenu {
            let m = NSMenu(title: title), i = NSMenuItem()
            for (t, action, key) in items {
                m.addItem(t.isEmpty ? .separator() : NSMenuItem(title: t, action: Selector(action), keyEquivalent: key))
            }
            i.submenu = m
            all.addItem(i)
            return m
        }
        _ = menu(name, [
            ("About \(name)", "orderFrontStandardAboutPanel:", ""), ("", "", ""), ("Hide \(name)", "hide:", "h"), ("Quit \(name)", "terminate:", "q"),
        ])
        _ = menu("File", [("Close", "performClose:", "w")])
        _ = menu("Edit", [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("", "", ""),
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
        ])
        _ = menu("View", [("Larger", "zoomIn:", "+"), ("Smaller", "zoomOut:", "-"), ("Actual Size", "zoomReset:", "0")])
        menu("Commands", []).delegate = shared
        NSApplication.shared.windowsMenu = menu("Window", [("Minimize", "performMiniaturize:", "m"), ("Zoom", "performZoom:", "")])
        return all
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let v = NSApplication.shared.keyWindow?.contentView as? HostView else { return }
        for e in v.surface.ui.outline().elements where e.role == .command {
            let i = NSMenuItem(title: e.label, action: #selector(run), keyEquivalent: "")
            i.target = self; i.representedObject = e.id; i.isEnabled = !e.state.contains(.disabled)
            menu.addItem(i)
        }
    }
    @objc private func run(_ i: NSMenuItem) {
        guard let id = i.representedObject as? NodeID, let v = NSApplication.shared.keyWindow?.contentView as? HostView else { return }
        _ = v.surface.with { $0.apply(Command(id, .press, by: .person)) }
    }
}

/// What is in a window.
final class HostView: NSView, @MainActor NSTextInputClient {
    let surface: Surface
    private var link: CADisplayLink?, minute: Task<Void, Never>?
    private var zoom = 1.0 { didSet { fit() } }
    private var known: [NodeID: AccessElement] = [:], top: [AccessElement] = [], hasReader = false

    init(_ body: @escaping (inout UI) -> Void) throws {
        surface = try Surface(body)
        super.init(frame: .zero)
        wantsLayer = true
        layer = surface.layer
        surface.wake = { [weak self] in self?.link?.isPaused = false }
        if let l = NSLocale.preferredLanguages.first { surface.ui.setLocale(Locale(l)) }
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// AppKit keeps this link right itself: it is cleared before the window goes away.
    private var home: NSWindow? { unsafe window }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        minute?.cancel()
        guard home != nil else { return }
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        surface.followSun()
        fit()
        minute = Task.immediate { [weak self] in
            while (try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))) != nil { self?.surface.followSun(); self?.surface.wake() }
        }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
    private func fit() {
        surface.ui.setInsets(Edges(top: surface.inside(safeAreaInsets.top)))
        surface.resize(width: bounds.width, height: bounds.height, scale: Double(home?.backingScaleFactor ?? 2), zoom: zoom)
        surface.wake()
        // While a corner is dragged, the picture has to be there together with the window's new size.
        if inLiveResize {
            surface.layer.presentsWithTransaction = true; surface.draw(at: CACurrentMediaTime()); surface.layer.presentsWithTransaction = false
        }
    }
    @objc private func tick(_ l: CADisplayLink) {
        surface.draw(at: l.targetTimestamp)
        // Without anything to do there are no frames, and the processor sleeps.
        if !surface.needsFrame { l.isPaused = true }
    }

    @objc func zoomIn(_ sender: Any?) { zoom = min(zoom * 1.1, 3) }
    @objc func zoomOut(_ sender: Any?) { zoom = max(zoom / 1.1, 0.5) }
    @objc func zoomReset(_ sender: Any?) { zoom = 1 }

    // MARK: - Pointers

    override func updateTrackingAreas() {
        for a in trackingAreas { removeTrackingArea(a) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    private func pass(_ phase: PointerPhase, _ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if phase == .down, hasMarkedText() { inputContext?.discardMarkedText(); unmarkText() }
        let x = surface.inside(p.x), y = surface.inside(p.y)
        surface.with { $0.pointer(phase, x: x, y: y, clicks: phase == .down ? e.clickCount : 1, modifiers: modifiers(e)) }
    }
    override func mouseMoved(with e: NSEvent) { pass(.moved, e) }
    override func mouseDragged(with e: NSEvent) { pass(.moved, e) }
    override func mouseDown(with e: NSEvent) { pass(e.modifierFlags.contains(.control) ? .menu : .down, e) }
    override func mouseUp(with e: NSEvent) { pass(.up, e) }
    override func rightMouseDown(with e: NSEvent) { pass(.menu, e) }
    override func mouseExited(with e: NSEvent) { pass(.left, e) }
    override func scrollWheel(with e: NSEvent) {
        let k = e.hasPreciseScrollingDeltas ? 1.0 : 16.0, p = convert(e.locationInWindow, from: nil)
        let x = surface.inside(p.x), y = surface.inside(p.y), dx = surface.inside(e.scrollingDeltaX * k), dy = surface.inside(e.scrollingDeltaY * k)
        surface.with { $0.scroll(x: x, y: y, dx: dx, dy: dy) }
    }

    // MARK: - Keys

    private func modifiers(_ e: NSEvent) -> Modifiers {
        var m: Modifiers = []
        if e.modifierFlags.contains(.command) { m.insert(.command) }
        if e.modifierFlags.contains(.shift) { m.insert(.shift) }
        if e.modifierFlags.contains(.option) { m.insert(.option) }
        if e.modifierFlags.contains(.control) { m.insert(.control) }
        return m
    }
    private func chord(_ e: NSEvent) -> KeyChord? {
        let key: Key
        switch e.specialKey {
        case .some(.tab), .some(.backTab): key = .tab
        case .some(.carriageReturn), .some(.enter): key = .enter
        case .some(.upArrow): key = .up
        case .some(.downArrow): key = .down
        case .some(.leftArrow): key = .left
        case .some(.rightArrow): key = .right
        case .some(.pageUp): key = .pageUp
        case .some(.pageDown): key = .pageDown
        case .some(.home): key = .home
        case .some(.end): key = .end
        case .some(.delete): key = .delete
        default:
            guard let c = e.charactersIgnoringModifiers?.lowercased().unicodeScalars.first else { return nil }
            key = c == " " ? .space : c.value == 27 ? .escape : .character(c.value)
        }
        return KeyChord(key, modifiers(e))
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.contains(.command), let k = chord(e) else { return false }
        return surface.with { $0.key(k) }
    }
    override func keyDown(with e: NSEvent) {
        let isTyping = isEditing
        // While an input method composes, even Tab and Escape are its own.
        if !hasMarkedText(), let k = chord(e), !isTyping || [.tab, .escape].contains(k.key), surface.with({ $0.key(k) }) { return }
        if isTyping { interpretKeyEvents([e]) } else { super.keyDown(with: e) }
    }
    private var isEditing: Bool { surface.ui.withFocusedText { _ in true } ?? false }

    private func edit(_ body: (inout TextEditor) -> Void) {
        if !surface.with({ $0.editText(body) }) { NSSound.beep() }
        inputContext?.invalidateCharacterCoordinates()
    }
    override func doCommand(by s: Selector) {
        let name = NSStringFromSelector(s), extending = name.hasSuffix("AndModifySelection:")
        // `moveWordLeftAndModifySelection:` and its many relatives.
        switch extending ? String(name.dropLast("AndModifySelection:".count)) : String(name.dropLast()) {
        case "moveLeft": edit { $0.move(.left, extending: extending) }
        case "moveRight": edit { $0.move(.right, extending: extending) }
        case "moveUp": edit { $0.move(.up, extending: extending) }
        case "moveDown": edit { $0.move(.down, extending: extending) }
        case "moveForward": edit { $0.move(.character, forward: true, extending: extending) }
        case "moveBackward": edit { $0.move(.character, forward: false, extending: extending) }
        case "moveWordLeft": edit { $0.move(.left, by: .word, extending: extending) }
        case "moveWordRight": edit { $0.move(.right, by: .word, extending: extending) }
        case "moveToLeftEndOfLine": edit { $0.move(.left, by: .line, extending: extending) }
        case "moveToRightEndOfLine": edit { $0.move(.right, by: .line, extending: extending) }
        case "moveToBeginningOfLine": edit { $0.move(.line, forward: false, extending: extending) }
        case "moveToEndOfLine": edit { $0.move(.line, forward: true, extending: extending) }
        case "moveToBeginningOfParagraph", "moveParagraphBackward": edit { $0.move(.paragraph, forward: false, extending: extending) }
        case "moveToEndOfParagraph", "moveParagraphForward": edit { $0.move(.paragraph, forward: true, extending: extending) }
        case "moveToBeginningOfDocument": edit { $0.move(.document, forward: false, extending: extending) }
        case "moveToEndOfDocument": edit { $0.move(.document, forward: true, extending: extending) }
        case "deleteBackward": edit { $0.delete() }
        case "deleteForward": edit { $0.delete(forward: true) }
        case "deleteWordBackward": edit { $0.delete(.word) }
        case "deleteWordForward": edit { $0.delete(.word, forward: true) }
        case "deleteToBeginningOfLine": edit { $0.delete(.line) }
        case "deleteToEndOfLine", "deleteToEndOfParagraph": edit { $0.delete(.line, forward: true) }
        case "insertNewline", "insertLineBreak", "insertNewlineIgnoringFieldEditor": edit { $0.insert("\n") }
        default: break
        }
    }
    override func selectAll(_ sender: Any?) { edit { $0.selectAll() } }
    @objc func undo(_ sender: Any?) { change({ $0.undo() }, { $0.undo() }) }
    @objc func redo(_ sender: Any?) { change({ $0.redo() }, { $0.redo() }) }
    /// The text that has the keys goes first, then the program.
    private func change(_ text: (inout TextEditor) -> Bool, _ all: (inout UI) -> Bool) {
        var isDone = false
        surface.with { _ = $0.editText { isDone = text(&$0) }; if !isDone { isDone = all(&$0) } }
        if !isDone { NSSound.beep() }
    }
    @objc func copy(_ sender: Any?) {
        guard let s = surface.ui.withFocusedText({ $0.selectedText.string }), !s.isEmpty else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
    @objc func cut(_ sender: Any?) { copy(sender); if surface.ui.withFocusedText({ !$0.selection.isEmpty }) == true { edit { $0.delete() } } }
    @objc func paste(_ sender: Any?) { if let s = NSPasteboard.general.string(forType: .string) { edit { $0.insert(s) } } }

    // MARK: - Input methods

    // They count UTF-16 from the start of what they take for the text. That is the caret's paragraph here: counting from the
    // start of a long text for every letter would take longer than all the rest.
    private var context: (start: Int, text: String) {
        surface.ui.withFocusedText { e in
            let at = (e.markedRange ?? e.selection.range).lowerBound, l = e.layout, r = l.paragraphs[l.lines[l.line(at: TextPosition(at))].paragraph].range
            return (r.lowerBound, e.text.string(r))
        } ?? (0, "")
    }
    private func utf16(_ r: Range<Int>, _ c: (start: Int, text: String)) -> NSRange {
        func at(_ i: Int) -> Int {
            c.text.utf16.distance(from: c.text.startIndex, to: c.text.utf8.index(c.text.startIndex, offsetBy: min(max(0, i - c.start), c.text.utf8.count)))
        }
        let a = at(r.lowerBound)
        return NSRange(location: a, length: at(r.upperBound) - a)
    }
    private func bytes(_ r: NSRange, _ c: (start: Int, text: String)) -> Range<Int>? {
        guard r.location != NSNotFound, let s = Range(r, in: c.text) else { return nil }
        func at(_ i: String.Index) -> Int { c.start + c.text.utf8.distance(from: c.text.startIndex, to: i) }
        return at(s.lowerBound)..<at(s.upperBound)
    }
    private func plain(_ s: Any) -> String { (s as? NSAttributedString)?.string ?? s as? String ?? "" }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let range = bytes(replacementRange, context), s = plain(string)
        edit { e in
            if let range, e.markedRange == nil { e.selection = TextSelection(range) }
            e.insert(s)
        }
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let s = plain(string), range = bytes(replacementRange, context), part = bytes(selectedRange, (0, s))
        edit { e in
            if let range, e.markedRange == nil { e.selection = TextSelection(range) }
            e.mark(s, selection: part)
        }
    }
    func unmarkText() { _ = surface.with { $0.editText { $0.unmark() } } }
    private static let nowhere = NSRange(location: NSNotFound, length: 0)
    func selectedRange() -> NSRange { surface.ui.withFocusedText { $0.selection.range }.map { utf16($0, context) } ?? Self.nowhere }
    func markedRange() -> NSRange { surface.ui.withFocusedText { $0.markedRange }.flatMap { $0 }.map { utf16($0, context) } ?? Self.nowhere }
    func hasMarkedText() -> Bool { surface.ui.withFocusedText { $0.markedRange != nil } ?? false }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let c = context, r = NSIntersectionRange(range, NSRange(location: 0, length: c.text.utf16.count))
        guard r.length > 0, let s = Range(r, in: c.text) else { return nil }
        unsafe actualRange?.pointee = r
        return NSAttributedString(string: String(c.text[s]))
    }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let c = surface.ui.caretFrame, let window = home else { return .zero }
        var r = surface.outside(c)
        r.size.width = max(r.width, 1)
        if let b = bytes(range, context), let d = surface.ui.withFocusedText({ e in let a = e.layout.caret(at: TextPosition(b.lowerBound)).frame, n = e.caret.frame; return (a.x - n.x, a.y - n.y) }) {
            r.origin.x += surface.outside(Float(d.0)); r.origin.y += surface.outside(Float(d.1))
        }
        return window.convertToScreen(convert(r, to: nil))
    }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        if !hasReader { hasReader = true; tell() }
        return top
    }

    /// Brings the elements for VoiceOver up to date. They keep their identity.
    private func tell() {
        let o = surface.ui.outline()
        known = known.filter { o[$0.key] != nil }
        for e in o.elements { if let old = known[e.id] { old.told = e } else { known[e.id] = AccessElement(e, self) } }
        for i in o.elements.indices {
            let children = o.children(of: i).filter { o.elements[$0].role != .command }.compactMap { known[o.elements[$0].id] }
            if i == 0 { top = children } else { known[o.elements[i].id]?.setAccessibilityChildren(children) }
            for c in children { c.setAccessibilityParent(i == 0 ? self : known[o.elements[i].id]) }
        }
    }
    func outlineChanged() {
        // Nobody has ever asked.
        guard hasReader else { return }
        tell()
        unsafe NSAccessibility.post(element: self, notification: .layoutChanged)
        if let f = surface.ui.focused, let e = known[f] { unsafe NSAccessibility.post(element: e, notification: .focusedUIElementChanged) }
    }
    fileprivate func onScreen(_ f: UI.Frame) -> NSRect {
        home?.convertToScreen(convert(surface.outside(f), to: nil)) ?? .zero
    }
}

/// An element as VoiceOver sees it.
nonisolated final class AccessElement: NSAccessibilityElement {
    var told: Outline.Element
    private weak let view: HostView?
    init(_ e: Outline.Element, _ view: HostView) { told = e; self.view = view; super.init() }

    private func act(_ a: Command.Action) -> Bool {
        let id = told.id, view = view
        return MainActor.assumeIsolated {
            // The person has asked for it, whatever it is.
            guard let r = view?.surface.with({ $0.apply(Command(id, a, by: .person, isConfirmed: true)) }) else { return false }
            if case .done = r { return true }
            return false
        }
    }

    override func isAccessibilityElement() -> Bool { told.role != .group && told.role != .scroll }
    override func accessibilityFrame() -> NSRect {
        let f = told.frame, view = view; return MainActor.assumeIsolated { view?.onScreen(f) ?? .zero }
    }
    override func accessibilityLabel() -> String? { told.label }
    override func accessibilityRole() -> NSAccessibility.Role? {
        switch told.role {
        case .button, .command: .button
        case .link: .link
        case .toggle: .checkBox
        case .slider: .slider
        case .field: .textField
        case .list: .table
        case .row: .row
        case .scroll: .scrollArea
        case .popover: .popover
        case .progress: .progressIndicator
        case .image: .image
        case .heading, .text: .staticText
        default: .group
        }
    }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { told.role == .toggle ? .switch : nil }
    override func accessibilityValue() -> Any? {
        switch told.role {
        case .toggle: told.state.contains(.on) ? 1 : 0
        case .text, .heading: told.label
        default: told.value
        }
    }
    override func setAccessibilityValue(_ v: Any?) { if let s = v as? String { _ = act(.set(s)) } }
    override func isAccessibilityEnabled() -> Bool { !told.state.contains(.disabled) }
    override func isAccessibilitySelected() -> Bool { told.state.contains(.selected) }
    override func isAccessibilityFocused() -> Bool { told.state.contains(.focused) }
    override func setAccessibilityFocused(_ f: Bool) { if f { _ = act(.focus) } }
    override func accessibilityPerformPress() -> Bool { act(.press) }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        told.actions.filter { !["press", "set", "show"].contains($0) }.map { name in NSAccessibilityCustomAction(name: name) { [weak self] in self?.act(.perform(name)) ?? false } }
    }
    private func step(_ up: Bool) -> Bool {
        guard told.role == .slider, let v = Float(told.value) else { return false }
        return act(.set("\(v + (up ? 0.05 : -0.05))"))
    }
    override func accessibilityPerformIncrement() -> Bool { step(true) }
    override func accessibilityPerformDecrement() -> Bool { step(false) }
}
#endif
