// GalleryPages/AnswersPage.swift
// How an interface answers.

import Loom
import LoomViews

private struct Refused: Error {}
/// A server that is far away, and one that isn't there.
private func arrive(_ v: Bool) async throws { try await Task.sleep(for: .seconds(0.6)) }
private func getLost(_ v: Bool) async throws { try await Task.sleep(for: .seconds(0.8)); throw Refused() }

struct AnswersPage: View {
    @State private var cart = 2
    @State private var toasts: [Toast] = []
    @State private var status = "Boarding at gate 12"
    @State private var asks = false
    @State private var items = ["Notes from March", "Old draft"]
    @State private var password = ""
    @State private var wrong = 0
    @State private var isOpen = false
    @State private var like = Outbox(false, send: arrive)
    @State private var broken = Outbox(false, send: getLost)

    var body: some View {
        Sheet("Answers", "Everything says at once that it was heard, and then how it went.") {
            Section("It takes a while") {
                Flow(spacing: 10) {
                    AsyncButton("Send", symbol: .mail) { try await Task.sleep(for: .seconds(1.4)) }
                    AsyncButton("Send to nobody", symbol: .mail) { try await Task.sleep(for: .seconds(0.8)); throw Refused() }
                    ProgressView("Loading")
                }
            }
            Section("It is there before it has arrived") {
                Flow(spacing: 10) {
                    Like(title: "Like", outbox: like)
                    Like(title: "Like, offline", outbox: broken)
                }
            }
            Section("It can't be taken back") {
                HStack(spacing: 10) {
                    HoldButton("Hold to delete", symbol: .trash) { if !items.isEmpty { items.removeLast() } }
                    Button("Ask first…", role: .destructive) { asks = true }
                }
                ForEach(items, id: { $0 }) { Label($0, symbol: .document).animation(Animation.smooth.delay(0.12)).transition(.opacity) }
            }
            .alert("Delete everything?", isPresented: $asks, message: "Nobody can bring it back.") {
                Button("Keep") {}
                Button("Delete", role: .destructive) { items = [] }.buttonStyle(.prominent)
            }
            Section("Something has changed") {
                HStack(spacing: 14) {
                    Button("Add to cart", symbol: .cart) { cart += 1 }.buttonStyle(.prominent)
                    Text("\(cart)").font(TextLook(22, Typeface(weight: 700))).rolling().monospacedDigit().reaction(.bounce, on: cart)
                    Spacer()
                    Button("Tell me", symbol: .bell) { toasts.append(Toast("Message \(toasts.count + 1) has come", symbol: .mail)) }
                }
                HStack(spacing: 14) {
                    DecodedText(status).font(.heading)
                    Spacer()
                    Button("News", symbol: .refresh) { status = status.hasPrefix("B") ? "Delayed by 25 minutes" : "Boarding at gate 12" }
                }
            }
            Section("No") {
                HStack(spacing: 10) {
                    TextField("Password", text: $password).onSubmit { wrong += 1 }.frame(width: 220).reaction(.shake, on: wrong)
                    Button("Open", symbol: .lock) { wrong += 1 }
                }
            }
        }
        .toasts($toasts)
    }
}
private struct Like: View {
    let title: String, outbox: Outbox<Bool>
    var body: some View {
        Button(title, symbol: outbox.value ? .heartFilled : .heart) { outbox.binding.wrappedValue.toggle() }
            .symbolReaction(.bounce, on: outbox.value).reaction(.shake, on: outbox.failures)
    }
}
