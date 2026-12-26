// LoomViews/Feedback.swift
// How an interface answers: that it has heard, that it works on it, and how that went.

public import Loom
import LoomFlow
public import VectorSymbols

// MARK: - Buttons that take time

/// A button that has to be held until it does something. It fills up meanwhile, and empties at once when it is let go.
///
/// For what can't be taken back, where asking in words would be too much.
public struct HoldButton: Primitive {
    let title: String, symbol: Symbol?, seconds: Double, action: () -> Void
    public init(_ title: String, symbol: Symbol? = nil, seconds: Double = 2, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.seconds = seconds; self.action = action
    }
    public func _make(_ box: Box, _ ui: inout UI) { ui.apart(box) { $0.holdButton(title, symbol: symbol, seconds: seconds, action: Scope.action(action)) } }
}

/// A button for something that takes a while. It says itself that it is busy, that it is done, or that it didn't work.
///
///     AsyncButton("Send", symbol: .share) { try await mail.send() }
///
/// It is as wide in the end as it was in the beginning, and can't be pressed twice.
public struct AsyncButton: View {
    private enum Phase { case idle, busy, done }
    @State private var phase = Phase.idle
    @State private var run = 0
    @State private var failures = 0
    let title: String, symbol: Symbol, action: () async throws -> Void
    public init(_ title: String, symbol: Symbol = .arrowForward, action: @escaping () async throws -> Void) { self.title = title; self.symbol = symbol; self.action = action }

    public var body: some View {
        Button(title, symbol: phase == .busy ? .spinner : phase == .done ? .checkCircle : symbol) { run += 1 }
            .symbolEffect(phase == .busy ? .spin : .none)
            .symbolReaction(.redraw, on: phase == .done)
            .disabled(phase == .busy)
            .reaction(.shake, on: failures)
            .task(id: run) {
                if run == 0 { return }
                phase = .busy
                do { try await action(); phase = .done } catch { failures += 1; phase = .idle; return }
                try? await Task.sleep(for: .seconds(1.5))
                phase = .idle
            }
    }
}

// MARK: - Answers before they are there

/// A value that is kept somewhere far away, and shown as if it had arrived already.
///
///     let isLiked = Outbox(false) { try await server.like($0) }
///     Toggle("Like", isOn: isLiked.binding)
///
/// A change is seen at once. If sending it fails, the value goes back to what is known to be there, and ``failures`` counts one more:
/// `.reaction(.shake, on: isLiked.failures)`. However fast somebody changes their mind, only one change is on its way at a time, and what
/// is sent last is what is seen last.
public final class Outbox<Value: Equatable> {
    @Shared public private(set) var value: Value
    @Shared public private(set) var failures = 0
    private var arrived: Value, isSending = false
    private let send: (Value) async throws -> Void
    public init(_ value: Value, send: @escaping (Value) async throws -> Void) {
        _value = Shared(wrappedValue: value); arrived = value; self.send = send
    }
    nonisolated deinit {}
    public var binding: Binding<Value> { Binding(get: { self.value }, set: { self.change(to: $0) }) }

    private func change(to v: Value) {
        value = v
        if isSending { return }
        isSending = true
        Task {
            while value != arrived {
                let next = value
                do { try await send(next); arrived = next } catch { value = arrived; failures += 1 }
            }
            isSending = false
        }
    }
}

// MARK: - Toasts

/// Something that is said without an answer being needed.
public struct Toast: Identifiable, Equatable {
    public let id: UInt64, text: String, symbol: Symbol?
    /// - Parameter symbol: Says at a glance what kind of news it is.
    public init(_ text: String, symbol: Symbol? = nil) { id = Scope.nextNumber(); self.text = text; self.symbol = symbol }
}
extension View {
    /// Shows what is in a list at the lower edge, the newest in front. Each goes by itself after a while.
    ///
    /// Under a pointer they spread out, and none of them goes as long as it is there.
    public func toasts(_ list: Binding<[Toast]>, seconds: Double = 4) -> some View { overlay(alignment: .bottom) { Toasts(list: list, seconds: seconds) } }
}
private struct Toasts: View {
    @Binding var list: [Toast]
    let seconds: Double
    @State private var isOpen = false
    var body: some View {
        ZStack(alignment: .bottom) {
            ForEach(list) { t in
                let depth = list.count - 1 - (list.firstIndex { $0.id == t.id } ?? 0), k = Double(depth)
                HStack(spacing: 8) {
                    if let s = t.symbol { Image(s) }
                    Text(t.text)
                    Button("Close", symbol: .cross) { list.removeAll { $0.id == t.id } }.titles(false).buttonStyle(.borderless)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .glass(.floating, radius: 20)
                .offset(y: Float(isOpen ? -46 * k : -9 * k))
                .scaleEffect(isOpen ? 1 : 1 - 0.05 * k)
                .opacity(depth < (isOpen ? 8 : 3) ? 1 : 0)
                .animation()
                .transition(.offset(y: 60).combined(with: .opacity))
                .task(id: isOpen) {
                    if isOpen { return }
                    guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return }
                    list.removeAll { $0.id == t.id }
                }
            }
        }
        .onHover { isOpen = $0 }
        .padding(16)
    }
}

// MARK: - Texts that change

/// A text whose letters settle one after the other when it is another one, as on a departure board.
///
/// Use it once on a page, for something that has just been found out.
public struct DecodedText: View {
    let string: String
    @State private var shown = Int.max
    @State private var round = 0
    @Environment({ $0.prefersLessMotion }) private var isCalm
    public init(_ string: String) { self.string = string }
    private var letters: String {
        let signs = Array("ABCDEFGHKLMNPRSTUVXYZ0123456789"), n = string.count
        if shown >= n || isCalm { return string }
        return String(string.enumerated().map { i, c in i < shown || c == " " ? c : signs[(i * 7 + round * 13) % signs.count] })
    }
    public var body: some View {
        // Those who hear it hear it once, and right.
        Text(letters).monospacedDigit().accessibilityLabel(string).task(id: string) {
            if isCalm { return }
            for i in 0...string.count * 3 {
                shown = i / 3; round = i
                guard (try? await Task.sleep(for: .milliseconds(30))) != nil else { return }
            }
            shown = .max
        }
    }
}

extension View {
    /// Comes in a moment after those before it, so that the eye is led from the first to the last.
    /// - Parameters:
    ///   - index: Which one it is. From the tenth on, all come together: nobody wants to wait for a list.
    ///   - step: Seconds between one and the next.
    public func staggered(_ index: Int, step: Double = 0.05) -> some View {
        transition(Transition.offset(y: 12).combined(with: .opacity).delay(Double(min(index, 10)) * step).always())
    }
}
