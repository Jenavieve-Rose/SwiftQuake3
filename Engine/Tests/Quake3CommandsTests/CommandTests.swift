// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Cases of commands and the command buffer that the traces don't hold.
@Suite("Commands")
struct CommandTests {
    @Test("Arguments out of range are empty, and joining starts where asked")
    func readsArguments() {
        let arguments = CommandArguments(tokenizing: "say \"hello there\" you")
        #expect(arguments[1] == "hello there")
        #expect(arguments[3].isEmpty && arguments[-1].isEmpty)
        #expect(arguments.joined(from: 2) == "you")
        #expect(arguments.joined(from: 9).isEmpty)
        #expect(arguments.original == "say \"hello there\" you")
    }

    @Test("Text stops at a zero byte, as a C string does")
    func stopsAtZeroByte() throws {
        var buffer = CommandBuffer()
        try buffer.append("one\0two")
        let lines = [buffer.nextLine(), buffer.nextLine()]
        #expect(lines == ["one", nil])
    }

    @Test("A negative wait blocks the buffer, because id counts it down from below zero")
    func negativeWaitBlocks() throws {
        var console = ConsoleReplay()
        console.addCommandText("wait -1;echo never")
        for _ in 0..<5 { try console.executeCommandBuffer() }
        let rows = console.takeRows()
        #expect(rows.isEmpty)
        #expect(console.commandBuffer.count == 10)
        #expect(console.commandBuffer.waitFrames == -6)
    }

    @Test("A command that fails leaves the rest of the buffer for the next frame")
    func errorKeepsRestOfBuffer() throws {
        var console = ConsoleReplay()
        console.addCommand("fail") { _, _ throws(EngineError) in throw .drop("stop") }
        console.addCommandText("fail;echo after")
        #expect(throws: EngineError.drop("stop")) { try console.executeCommandBuffer() }
        try console.executeCommandBuffer()
        let rows = console.takeRows()
        #expect(rows == [["print", "after \n"]])
    }

    @Test("A script longer than the buffer is refused whole")
    func refusesLongScript() throws {
        var console = ConsoleReplay()
        console.insertCommandText(String(repeating: "x", count: CommandBuffer.capacity))
        #expect(console.commandBuffer.count == 0)
        let rows = console.takeRows()
        #expect(rows == [["print", "Cbuf_InsertText overflowed\n"]])
    }
}
