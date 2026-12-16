// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Client
import Quake3Commands
import Quake3Host
import Quake3Networking
import Quake3TestSupport
import Testing

/// T13.2 and T13.3: the Mac keyboard's table, typed characters, and keys let go when focus is lost.
@Suite("Input capture")
struct InputTests {
    @Test("T13.2: every key of the Mac keyboard maps to the engine's key in its place")
    func keyTable() {
        let letters = Array("asdfhgzxcv").map { $0.unicodeScalars.first ?? " " }
        for (virtualKey, letter) in zip([0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09], letters) {
            #expect(MacKeyboard.keyCode(forVirtualKey: UInt16(virtualKey)) == KeyCode(letter))
        }
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x0D) == KeyCode("w"))
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x32) == KeyCode("`"))
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x12) == KeyCode("1"))
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x1D) == KeyCode("0"))
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x24) == .enter)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x35) == .escape)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x33) == .backspace)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x75) == .delete)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x7E) == .upArrow)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x3B) == .control)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x3E) == .control)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x37) == .command)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x59) == .keypadHome)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x4C) == .keypadEnter)
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x7A) == KeyCode.function(1))
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x71) == KeyCode.function(15))
        #expect(MacKeyboard.keyCode(forVirtualKey: 0x3F) == nil)
        let mapped = (0...0x7F).compactMap { MacKeyboard.keyCode(forVirtualKey: UInt16($0)) }
        #expect(mapped.count == 105)
        #expect(Set(mapped).count == 100)
    }

    @Test("T13.2: modifier flags say which modifier is down")
    func modifierFlags() {
        #expect(MacKeyboard.isModifierDown(.shift, flags: 1 << 17))
        #expect(!MacKeyboard.isModifierDown(.shift, flags: 1 << 18))
        #expect(MacKeyboard.isModifierDown(.control, flags: 1 << 18))
        #expect(MacKeyboard.isModifierDown(.alt, flags: 1 << 19))
        #expect(MacKeyboard.isModifierDown(.command, flags: 1 << 20))
        #expect(MacKeyboard.isModifierDown(.capsLock, flags: 1 << 16))
        #expect(!MacKeyboard.isModifierDown(.enter, flags: UInt.max))
        #expect(MacKeyboard.isModifier(.shift) && !MacKeyboard.isModifier(KeyCode("a")))
    }

    @Test("T13.3: the keys held when focus is lost are all let go, once")
    func heldKeysRelease() {
        var held = HeldKeys()
        held.record(.upArrow, isDown: true)
        held.record(.control, isDown: true)
        held.record(KeyCode("a"), isDown: true)
        held.record(KeyCode("a"), isDown: false)
        #expect(held.isDown(.upArrow))
        #expect(held.releaseAll() == [.upArrow, .control])
        #expect(held.releaseAll().isEmpty)
    }
}

/// T13.2 and T13.3 through a running host: characters reach the console, and posted releases stop a held key.
@Suite("Input capture in a session", .tags(.retailData), .enabled(if: RetailData.isAvailable))
@ClientActor
struct SessionInputTests {
    @Test("T13.2: characters typed and pasted on the console reach its line")
    func charactersReachConsole() async throws {
        let session = try await HostSession.start(commandLine: "")
        session.host.client.readClipboard = { "map q3dm1\nquit" }
        await session.run(frames: 5)
        session.post(.key(KeyCode("`"), isDown: true))
        session.post(.key(KeyCode("`"), isDown: false))
        for character in "echo ".utf8 { session.post(.character(character)) }
        session.post(.key(.shift, isDown: true))
        session.post(.key(.insert, isDown: true))
        session.post(.key(.insert, isDown: false))
        session.post(.key(.shift, isDown: false))
        await session.run(frames: 2)
        #expect(session.host.client.keyCatchers.contains(.console))
        #expect(session.host.client.consoleField.text == "echo map q3dm1")
    }

    @Test("T13.3: a held move key stops when its release is posted on focus loss")
    func focusLossStopsMoving() async throws {
        let session = try await HostSession.start(commandLine: "+set g_doWarmup 0 +map q3dm1")
        try #require(await session.run(until: { $0.client.state == .active }, frames: 600))
        await session.run(frames: 30)
        var held = HeldKeys()
        session.post(.key(.upArrow, isDown: true))
        held.record(.upArrow, isDown: true)
        await session.run(frames: 30)
        for key in held.releaseAll() { session.post(.key(key, isDown: false)) }
        await session.run(frames: 60)
        let stopped = session.host.client.level.snapshot.player.origin
        await session.run(frames: 30)
        let player = session.host.client.level.snapshot.player
        #expect(player.origin == stopped)
        #expect(player.velocity == .zero)
    }
}
