// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Testing

@testable import Quake3Game

/// Checks the pure parts of the bots' deathmatch AI, chunk 14.9c.
///
/// The parts are from the second half of `ai_dmq3.c`: a mover's direction, the activate goal stack's slots
/// (`BotPushOntoActivateGoalStack`, `BotPopFromActivateGoalStack`, `BotIsGoingToActivateEntity`) and the text
/// helpers of the console messages. The rest needs a game with bots and the bot library; T14.8's scenarios
/// compare it with the bytecode's.
@Suite("Bot deathmatch frame")
struct BotActivateTests {
    /// Returns an activate goal for a game entity that must be activated by a time.
    ///
    /// - Parameters:
    ///   - entity: The game entity the goal activates.
    ///   - time: The time by which the bot must have activated it, in seconds.
    /// - Returns: The goal.
    private func goal(entity: Int32, time: Float = 100) -> BotActivateGoal {
        var goal = BotActivateGoal()
        goal.goal.entity = entity
        goal.time = time
        return goal
    }

    @Test("A mover's angle gives its direction, with id's two codes for up and down")
    func moveDirection() throws {
        #expect(try NativeGame.moveDirection(forAngles: Vector3(0, -1, 0)) == Vector3(0, 0, 1))
        #expect(try NativeGame.moveDirection(forAngles: Vector3(0, -2, 0)) == Vector3(0, 0, -1))
        let east = try NativeGame.moveDirection(forAngles: Vector3(0, 0, 0))
        #expect(east == Vector3(1, 0, 0))
        let north = try NativeGame.moveDirection(forAngles: Vector3(0, 90, 0))
        #expect(north == GameMath.directions(of: Vector3(0, 90, 0)).forward)
        #expect(abs(north.x) < 1e-6 && abs(north.y - 1) < 1e-6 && north.z == 0)
    }

    @Test("The stack holds eight goals, last pushed on top, and pops them in reverse")
    func stackOrder() {
        var state = BotState()
        #expect(state.topActivateGoal == nil)
        for entity in 1...8 {
            let pushed = state.pushActivateGoal(goal(entity: Int32(entity)), now: 1)
            #expect(pushed)
        }
        let ninth = state.pushActivateGoal(goal(entity: 9), now: 1)
        #expect(!ninth, "no free slot")
        var popped: [Int32] = []
        while let top = state.topActivateGoal {
            popped.append(top.goal.entity)
            state.releaseTopActivateGoal(now: 2)
        }
        #expect(popped == [8, 7, 6, 5, 4, 3, 2, 1])
        state.releaseTopActivateGoal(now: 3)
        #expect(state.activateStack == nil, "an empty stack stays empty")
    }

    @Test("A pushed goal takes the free slot let go longest ago")
    func slotReuse() {
        var state = BotState()
        for entity in 1...8 { state.pushActivateGoal(goal(entity: Int32(entity)), now: 1) }
        state.releaseTopActivateGoal(now: 2)  // slot 7
        state.releaseTopActivateGoal(now: 3)  // slot 6
        state.releaseTopActivateGoal(now: 4)  // slot 5
        let pushed = state.pushActivateGoal(goal(entity: 20), now: 5)
        #expect(pushed)
        #expect(state.activateStack == 7)
        #expect(state.topActivateGoal?.next == 4, "the new top sits on the goal that was below the popped ones")
        #expect(state.topActivateGoal?.isInUse == true)
    }

    @Test("A bot is going to activate an entity while its goal's time runs, and two seconds after letting it go")
    func goingToActivate() {
        var state = BotState()
        state.pushActivateGoal(goal(entity: 42, time: 10), now: 1)
        #expect(state.isGoingToActivate(entity: 42, now: 5))
        #expect(!state.isGoingToActivate(entity: 43, now: 5))
        #expect(!state.isGoingToActivate(entity: 42, now: 11), "the goal's time ran out")
        state.releaseTopActivateGoal(now: 11)
        #expect(state.isGoingToActivate(entity: 42, now: 12.5))
        #expect(!state.isGoingToActivate(entity: 42, now: 13.5))
    }

    @Test("Changing the top goal writes its slot")
    func topWrite() {
        var state = BotState()
        state.topActivateGoal?.time = 5
        #expect(state.activateGoalSlots.allSatisfy { $0.time == 0 }, "an empty stack ignores writes")
        state.pushActivateGoal(goal(entity: 1, time: 10), now: 1)
        state.topActivateGoal?.time = 0
        #expect(state.activateGoalSlots[0].time == 0)
    }

    @Test("Text is cut and spliced by bytes, as id's buffers and pointers do")
    func textHelpers() {
        #expect(NativeGame.cutToBuffer("abcdef", capacity: 4) == "abc")
        #expect(NativeGame.cutToBuffer("abc", capacity: 4) == "abc")
        #expect(NativeGame.tail(of: "Sarge: hi", from: 7) == "hi")
        #expect(NativeGame.tail(of: "hi", from: 5) == "")
        #expect(NativeGame.replacingTail(of: "Sarge: hi  there", from: 7, with: "hi there") == "Sarge: hi there")
        #expect(NativeGame.replacingTail(of: "a\u{E9}b", from: 1, with: "c") == "ac", "one scalar per byte")
    }
}
