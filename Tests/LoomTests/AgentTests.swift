import Loom
import LoomAgents
import LoomFlow
import Testing

@Suite struct AgentTests {
    let me = Author(rawValue: 7)

    /// A small shop, driven with nothing but text.
    func shop(_ count: Cell<Int>, _ name: Cell<String>, _ on: Cell<Bool>) -> UI {
        UI(fonts: fonts) { ui in
            ui.group("Order") { ui in
                ui.field("Name", name)
                ui.toggle("Gift", on)
                ui.button("Add") { e in e[count] += 1 }
                ui.enabled(ui[count] > 0) { ui in ui.button("Buy", isGrave: true) { e in e[count] = 0 } }
                ui.text("\(ui[count]) things")
            }
            ui.list("Things", count: 1000, rowHeight: 20) { ui, i in ui.text("thing \(i + 1)") }
            ui.command("Help", key: .command("h")) { _ in }
        }
    }
    func id(_ line: String) -> String { String(line.split(separator: " ").first ?? "") }

    @Test func `an agent finds its way and does things`() {
        let count = Cell(0, undoable: true), name = Cell(""), on = Cell(false)
        var ui = shop(count, name, on)
        func say(_ s: String) -> String { let a = ui.answer(s, by: me); ui.update(width: 500, height: 400, scale: 2, time: 0); return a }
        _ = say("help")
        let look = say("look depth 1")
        #expect(look.contains("group \"Order\"") && look.contains("inside") && look.contains("list \"Things\" = \"1000\" [show]") && look.contains("command \"Help\" [press]"))
        let add = id(say("find add button")), buy = id(say("find buy button"))
        #expect(say("press \(buy)").hasPrefix("disabled"))
        #expect(say("press \(add)").hasPrefix("done"))
        #expect(count.value == 1)
        #expect(say("press \(buy)").hasPrefix("this can't be undone"))
        #expect(count.value == 1)
        #expect(say("undo").hasPrefix("done") && count.value == 0)
        _ = say("press \(add)")
        #expect(say("press \(buy) confirm").hasPrefix("done") && count.value == 0)
        #expect(say("set \(id(say("find name field"))) \"Ada \\\"L\\\"\"").hasPrefix("done") && name.value == "Ada \"L\"")
        #expect(say("set \(id(say("find gift"))) on").hasPrefix("done") && on.value)
        #expect(say("press @9999").hasPrefix("gone"))
        #expect(say("dance").hasPrefix("mistake"))
        let list = id(say("find things list"))
        #expect(say("rows \(list) 500 2") == "row 500: thing 500;\nrow 501: thing 501;\n")
        #expect(say("show \(list) 900").hasPrefix("done") && say("find \"thing 900\"").contains("thing 900"))
    }

    @Test func `changes since an epoch are only those`() {
        let count = Cell(0), name = Cell(""), on = Cell(false)
        var ui = shop(count, name, on)
        ui.update(width: 500, height: 400, scale: 2, time: 0)
        let before = ui.epoch
        #expect(ui.answer("changes \(before)", by: me) == "epoch \(before)\n")
        ui.edit(by: me) { $0[count] = 5 }
        ui.update(width: 500, height: 400, scale: 2, time: 0)
        let news = ui.answer("changes \(before)", by: me).split(separator: "\n")
        // "Buy" is enabled now, and the text is another one.
        #expect(news.count == 3 && news[1].contains("\"Buy\"") && news[2].contains("5 things\" in \"Order\""), "\(news)")
        let o = ui.outline()
        #expect(o.elements[o.find("5 things")[0]].author == me)
    }

    @Test func `who comes too late hears of it`() {
        let count = Cell(0), name = Cell("a"), on = Cell(false)
        var ui = shop(count, name, on)
        ui.update(width: 500, height: 400, scale: 2, time: 0)
        let seen = ui.epoch, field = ui.outline().elements.first { $0.role == .field }!.id
        #expect(ui.apply(Command(field, .set("first"), by: me, seen: seen)) == .done(epoch: seen + 1))
        ui.update(width: 500, height: 400, scale: 2, time: 0)
        #expect(ui.apply(Command(field, .set("second"), by: Author(rawValue: 8), seen: seen)) == .changed(epoch: seen + 1))
        #expect(name.value == "first")
    }

    @Test func `ten thousand agents read at once while one writes`() async {
        let count = Cell(0), name = Cell(""), on = Cell(false)
        var ui = shop(count, name, on)
        ui.update(width: 500, height: 400, scale: 2, time: 0)
        for round in 1...3 {
            ui.edit { $0[count] = round }
            ui.update(width: 500, height: 400, scale: 2, time: 0)
            let o = ui.outline(), teller = Teller()
            let right = await withTaskGroup(of: Bool.self) { g in
                for _ in 0..<10_000 { g.addTask { teller.answer(.find("things", .text), o)?.contains("\(round) things") == true } }
                return await g.reduce(into: 0) { $0 += $1 ? 1 : 0 }
            }
            #expect(right == 10_000)
        }
    }

    @Test(arguments: ["press", "press 12", "set @1", "look depth x", "find \"open", "press @1.2.3", "press @99999999999", "press @1 maybe", "find a nothing"])
    func `mistakes are told`(line: String) { #expect(throws: Request.Mistake.self) { try Request(line) } }

    @Test func `requests are read as they are meant`() throws {
        #expect(try Request("press @12.3 seen 4 confirm") == .act(NodeID(index: 12, generation: 3), .press, seen: 4, isConfirmed: true))
        #expect(try Request("look @5 depth 9") == .look(NodeID(index: 5, generation: 0), depth: 9))
        #expect(try Request("  set @1 \"a b\\nc\" ") == .act(NodeID(index: 1, generation: 0), .set("a b\nc"), seen: nil, isConfirmed: false))
    }
}
