// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Testing

@testable import Quake3Game

/// Checks the pure parts of the bots' deathmatch AI, chunk 14.9b.
///
/// The parts are from the first half of `ai_dmq3.c`: the field of vision, `stristr`, the capture the flag task
/// chances and the waypoint search. The rest needs a game with bots and the bot library; T14.8's scenarios
/// compare it with the bytecode's.
@Suite("Bot deathmatch AI")
struct BotDeathmatchTests {
    @Test("The field of vision is half the width each side, in pitch and yaw, across 0 and 360")
    func fieldOfVision() throws {
        func sees(_ view: Vector3, _ width: Float, _ target: Vector3) throws -> Bool {
            try NativeGame.isInFieldOfVision(viewAngles: view, fieldOfView: width, angles: target)
        }
        #expect(try sees(Vector3(0, 0, 0), 90, Vector3(0, 44, 0)))
        #expect(try !sees(Vector3(0, 0, 0), 90, Vector3(0, 46, 0)))
        #expect(try sees(Vector3(0, 350, 0), 90, Vector3(0, 10, 0)))
        #expect(try sees(Vector3(0, 10, 0), 90, Vector3(0, 350, 0)))
        #expect(try !sees(Vector3(0, 0, 0), 90, Vector3(300, 0, 0)))
        #expect(try sees(Vector3(0, 0, 0), 90, Vector3(320, 0, 0)))
        #expect(try sees(Vector3(0, 0, 0), 360, Vector3(180, 180, 0)))
        #expect(try sees(Vector3(0, 0, 0), 20, Vector3(0, 0, 170)), "roll is ignored")
    }

    @Test("stristr finds a pattern ignoring case, and an empty text holds nothing")
    func offsetIgnoringCase() throws {
        #expect(try NativeGame.offsetIgnoringCase(of: "BLUE", in: "the blue flag") == 4)
        #expect(try NativeGame.offsetIgnoringCase(of: "flag", in: "the blue FLAG") == 9)
        #expect(try NativeGame.offsetIgnoringCase(of: "", in: "abc") == 0)
        #expect(try NativeGame.offsetIgnoringCase(of: "x", in: "") == nil)
        #expect(try NativeGame.offsetIgnoringCase(of: "", in: "") == nil)
        #expect(try NativeGame.offsetIgnoringCase(of: "abcd", in: "xabc") == nil)
    }

    @Test("A bot's task preference sets the chances of attacking and defending in capture the flag")
    func ctfTaskLimits() {
        #expect(NativeGame.ctfTaskLimits([]) == (0.4, 0.7))
        #expect(NativeGame.ctfTaskLimits(.attacker) == (0.7, 0.9))
        #expect(NativeGame.ctfTaskLimits(.defender) == (0.2, 0.9))
        #expect(NativeGame.ctfTaskLimits([.attacker, .defender]) == (0.7, 0.9))
    }

    @Test("A waypoint is found by its name, ignoring case")
    func waypointSearch() throws {
        let points = ["red base", "Blue Base", "blue base"].map { BotWaypoint(name: $0, goal: BotGoal()) }
        #expect(try NativeGame.waypointIndex(named: "BLUE BASE", in: points) == 1)
        #expect(try NativeGame.waypointIndex(named: "red base", in: points) == 0)
        #expect(try NativeGame.waypointIndex(named: "mid", in: points) == nil)
    }
}
