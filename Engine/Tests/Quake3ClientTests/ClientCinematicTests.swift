// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// The parts of the client's films that id's capture doesn't reach: the start-up films, films that can't play,
/// handles out of range, and the `cinematic` command on a clock that doesn't move (T13.5).
///
/// The films are those of `assets-roq.txt`, played through a ``CinematicReplay``.
@Suite("Client cinematics")
struct ClientCinematicTests {
    /// Returns a replay whose game folder holds the synthetic films of `assets-roq.txt`.
    ///
    /// - Returns: The replay.
    /// - Throws: The file system's error when the films can't be written.
    private func replay() throws -> CinematicReplay {
        try CinematicReplay(try ReferenceTrace(named: "assets-roq.txt"))
    }

    @Test("The first start queues id's logo and then the intro, and marks the intro played")
    func firstStartQueuesIntro() throws {
        let replay = try replay()
        let client = replay.client
        client.commands.remove("cinematic")
        client.shell.addCommand("cinematic") { arguments, client throws(EngineError) in
            try client.setVariable("probe", to: client.variables.string("probe") + arguments.joined(from: 1) + ";")
        }
        try client.queueIntroduction()
        try client.shell.executeCommandBuffer()
        #expect(client.variables.string("probe") == "idlogo.RoQ;")
        #expect(client.variables.integer("com_introplayed") == 1)
        #expect(client.variables.string("nextmap") == "cinematic intro.RoQ")
    }

    @Test("A later start queues only id's logo")
    func laterStartQueuesLogo() throws {
        let replay = try replay()
        let client = replay.client
        try client.variables.register("com_introplayed", defaultValue: "0", flags: .archive)
        try client.setVariable("com_introplayed", to: "1")
        try client.queueIntroduction()
        #expect(client.variables.string("nextmap").isEmpty)
        #expect(client.variables.integer("com_introplayed") == 1)
    }

    @Test("A missing film, or a file that isn't a film, gives -1, and the next film still plays")
    func unplayableFilms() throws {
        // The replay holds the films' folder, so it must live as long as the client.
        let replay = try replay()
        let client = replay.client
        for name in ["missing.roq", "bad.roq"] {
            #expect(try client.playCinematic(name, area: SIMD4(0, 0, 640, 480), flags: []) == -1)
        }
        #expect(client.cinematics.slots.allSatisfy { $0.name.isEmpty || $0.film.status != .play })
        #expect(try client.playCinematic("synth.roq", area: SIMD4(0, 0, 64, 64), flags: []) >= 0)
    }

    @Test("Handles outside 0 to 15 end at once and draw nothing", arguments: [-1, 16, 1_000] as [Int32])
    func handlesOutOfRange(handle: Int32) throws {
        // The replay holds the films' folder, so it must live as long as the client.
        let replay = try replay()
        let client = replay.client
        #expect(try client.runCinematic(handle) == .endOfFile)
        #expect(try client.stopCinematic(handle) == .endOfFile)
        client.setCinematicExtents(handle, area: SIMD4(1, 2, 3, 4))
        client.drawCinematic(handle)
        client.uploadCinematic(handle)
        #expect(client.cinematics.slots.allSatisfy { $0.name.isEmpty })
    }

    @Test("The cinematic command returns on a clock that doesn't move, where id waits for ever")
    func stillClockCommand() throws {
        let replay = try replay()
        let client = replay.client
        try client.shell.executeNow("cinematic short.roq")
        #expect(client.state == .cinematic)
        #expect(client.cinematics.screen >= 0)
        try client.stopScreenCinematic()
        #expect(client.cinematics.screen == -1)
    }
}
