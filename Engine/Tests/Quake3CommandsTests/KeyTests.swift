// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Testing

/// Cases of keys and the edit field that the traces don't hold.
@Suite("Keys and the edit field")
struct KeyTests {
    @Test("Every key's name leads back to the key")
    func namesRoundTrip() {
        for value in UInt8.min...UInt8.max {
            let key = KeyCode(rawValue: value)
            #expect(KeyCode(named: key.name) == key)
        }
    }

    @Test("Families of keys have id's numbers")
    func numbersFamilies() {
        #expect(KeyCode.mouse(1)?.name == "MOUSE1")
        #expect(KeyCode.joystick(32)?.name == "JOY32")
        #expect(KeyCode.auxiliary(16)?.name == "AUX16")
        #expect(KeyCode.function(12)?.name == "F12")
        #expect(KeyCode.function(15)?.name == "0x9f")
        #expect(KeyCode.mouse(1) == .mouse1 && KeyCode.mouse(5) == .mouse5)
        // A mouse with more buttons than id knew has no key for them.
        #expect(KeyCode.mouse(0) == nil && KeyCode.mouse(6) == nil)
        #expect(KeyCode.function(16) == nil && KeyCode.joystick(33) == nil && KeyCode.auxiliary(17) == nil)
    }

    @Test("Releasing a key that was never pressed doesn't hide one that is held")
    func countsHeldKeys() {
        var states = KeyStates()
        states.update(.space, isDown: false)
        #expect(states.heldCount == 0)
        states.update(.shift, isDown: true)
        states.update(.space, isDown: true)
        #expect(states.modifiers == .shift)
        let released = states.releaseAll()
        #expect(released == [.space, .shift])
        #expect(states.heldCount == 0 && !states.isDown(.shift))
    }

    @Test("A field holds 255 bytes, and ctrl-e on a short line doesn't scroll it left of its start")
    func limitsField() {
        var field = EditField(visibleWidth: 20)
        for _ in 0..<300 { _ = field.type(UInt8(ascii: "x"), isOverstriking: false) }
        #expect(field.text.count == 255)
        for _ in 0..<5 { _ = field.type(UInt8(ascii: "y"), isOverstriking: true) }
        #expect(field.text == String(repeating: "x", count: 255))
        field.clear()
        _ = field.type(UInt8(ascii: "a"), isOverstriking: false)
        _ = field.type(5, isOverstriking: false)
        #expect(field.scroll == 0)
    }

    @Test("Pasting a ctrl-v doesn't paste again, and bytes of 0x80 or more are dropped")
    func pastesPlainText() {
        var field = EditField(visibleWidth: 20)
        field.paste("a\u{16}b\u{E9}c", isOverstriking: false)
        #expect(field.text == "abc")
    }

    @Test("Catchers are id's bits")
    func catcherBits() {
        #expect(KeyCatchers.console.rawValue == 1)
        #expect(([.userInterface, .message, .game] as KeyCatchers).rawValue == 14)
    }

    @Test("A very long binding and an empty one produce sensible commands")
    func bindingEdges() {
        var bindings = KeyBindings()
        bindings[.space] = ""
        #expect(bindings.commands(for: .space, isDown: true, time: 0) == ["", "\n"])
        #expect(bindings.commands(for: .space, isDown: false, time: 0).isEmpty)
        #expect(bindings.commands(for: .tab, isDown: true, time: 0).isEmpty)
        bindings[.tab] = "+a;;  ;b"
        #expect(bindings.commands(for: .tab, isDown: true, time: 7).joined() == "+a 9 7\nb\n")
    }
}
