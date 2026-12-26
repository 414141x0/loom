// Notes: a small program made of views.

import Loom
import LoomApple
import LoomViews

struct Note: Identifiable, Equatable { let id: Int, color: Color; var title: String, text: String, isDone = false }

final class Book {
    @Shared(undoable: true) var notes = [
        Note(id: 1, color: Color(0xF7B731), title: "Tea", text: "Two spoons, three minutes."),
        Note(id: 2, color: Color(0x3B82F6), title: "Papers", text: "Kubelka and Munk, 1931. How paint mixes."),
        Note(id: 3, color: Color(0xE8558A), title: "Call Ada", text: "About the engine.", isDone: true),
    ]
    private var next = 4
    func add(_ title: String) {
        let colors: [UInt32] = [0x22B07D, 0x8B5CF6, 0xF7B731, 0x3B82F6, 0xE8558A]
        notes.insert(Note(id: next, color: Color(colors[next % colors.count]), title: title, text: ""), at: 0)
        next += 1
    }
}

struct NoteRow: View {
    @Binding var note: Note
    let delete: () -> Void
    @State private var asks = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(note.title).font(.heading)
                if !note.text.isEmpty { Text(note.text).secondary() }
            }
            Spacer()
            Toggle("Done", isOn: $note.isDone)
            Button("Delete", role: .destructive) { asks = true }.buttonStyle(.borderless)
        }
        .padding(14)
        .glass(note.color)
        .animation()
        .alert("Delete “\(note.title)”?", isPresented: $asks) {
            Button("Keep") { asks = false }
            Button("Delete", role: .destructive) { asks = false; delete() }.buttonStyle(.prominent)
        }
    }
}

struct NotesPage: View {
    let book: Book
    @State private var title = ""

    var body: some View {
        ScrollView("Notes") {
            VStack(spacing: 10) {
                HStack {
                    TextField("What is it about?", text: $title)
                    Button("Add") { book.add(title); title = "" }.buttonStyle(.prominent).disabled(title.isEmpty)
                }
                ForEach(book.notes) { note in
                    NoteRow(note: Binding(get: { book.notes.first { $0.id == note.id } ?? note }, set: { new in book.notes = book.notes.map { $0.id == new.id ? new : $0 } })) { book.notes.removeAll { $0.id == note.id } }
                }
            }
            .frame(maxWidth: 560)
            .padding(20)
        }
    }
}

struct SettingsPage: View {
    @State private var name = "Ada"
    @State private var size = "Medium"
    @State private var volume = 0.6
    @State private var copies = 2
    @State private var sounds = true

    var body: some View {
        ScrollView("Settings") {
            VStack(spacing: 16) {
                Section("You") { TextField("Name", text: $name); Toggle("Sounds", isOn: $sounds); Slider("Volume", value: $volume) }
                Section("Paper") { Picker("Size", selection: $size, options: ["Small", "Medium", "Large"]); Stepper("Copies: \(copies)", value: $copies, in: 1...9) }
                NavigationLink("About") { Text("Notes, made with Loom.").navigationTitle("About") }.frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 460)
            .padding(20)
        }
    }
}

struct ContentView: View {
    let book: Book
    var body: some View {
        TabView {
            Tab("Notes") { NotesPage(book: book) }
            Tab("Settings") { NavigationStack { SettingsPage() } }
        }
    }
}

@main struct NotesApp: App {
    let book = Book()
    static let agents = Program.Agents.allowed
    var body: some Scene { WindowGroup("Notes", width: 760, height: 620) { ContentView(book: book) } }
}
