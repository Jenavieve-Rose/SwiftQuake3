// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking
import Quake3VM

extension PlayerState {
    /// Reads a player's state from the game module's memory (`playerState_t`, `q_shared.h`).
    ///
    /// The state is 117 four-byte words in id's order; vectors are floats with exactly the bits that are there.
    /// The server copies it into each snapshot it builds for the player (`SV_BuildClientSnapshot`,
    /// `sv_snapshot.c`).
    ///
    /// ```swift
    /// let address = try bridge.players.address(of: client, in: machine.memory)
    /// let state = PlayerState(at: address, in: machine.memory)
    /// ```
    ///
    /// - Parameters:
    ///   - player: The state's address, from `GameState.player(_:in:)`, which checks that all of it is in the
    ///     module's memory.
    ///   - memory: The module's memory.
    init(at player: VMAddress, in memory: borrowing VMMemory) {
        let start = player.rawValue
        self.init()
        readMovement(at: start, in: memory)
        readEventsAndView(at: start, in: memory)
    }

    /// Reads the fields that movement and animation use, the state's first 108 bytes.
    ///
    /// - Parameters:
    ///   - start: The state's address.
    ///   - memory: The module's memory.
    private mutating func readMovement(at start: Int32, in memory: borrowing VMMemory) {
        commandTime = memory.readInt32(at: start &+ 0)
        movementType = memory.readInt32(at: start &+ 4)
        bobCycle = memory.readInt32(at: start &+ 8)
        movementFlags = memory.readInt32(at: start &+ 12)
        movementTime = memory.readInt32(at: start &+ 16)
        origin = memory.stateVector(at: start &+ 20)
        velocity = memory.stateVector(at: start &+ 32)
        weaponTime = memory.readInt32(at: start &+ 44)
        gravity = memory.readInt32(at: start &+ 48)
        speed = memory.readInt32(at: start &+ 52)
        deltaAngles = memory.words(SIMD3<Int32>.self, at: start &+ 56)
        groundEntity = memory.readInt32(at: start &+ 68)
        legsTimer = memory.readInt32(at: start &+ 72)
        legsAnimation = memory.readInt32(at: start &+ 76)
        torsoTimer = memory.readInt32(at: start &+ 80)
        torsoAnimation = memory.readInt32(at: start &+ 84)
        movementDirection = memory.readInt32(at: start &+ 88)
        grapplePoint = memory.stateVector(at: start &+ 92)
        entityFlags = memory.readInt32(at: start &+ 104)
    }

    /// Reads the rest of the state from byte 108: events, the weapon, the view, damage, the four arrays and the
    /// counters after them.
    ///
    /// - Parameters:
    ///   - start: The state's address.
    ///   - memory: The module's memory.
    private mutating func readEventsAndView(at start: Int32, in memory: borrowing VMMemory) {
        eventSequence = memory.readInt32(at: start &+ 108)
        events = memory.words(SIMD2<Int32>.self, at: start &+ 112)
        eventParameters = memory.words(SIMD2<Int32>.self, at: start &+ 120)
        externalEvent = memory.readInt32(at: start &+ 128)
        externalEventParameter = memory.readInt32(at: start &+ 132)
        externalEventTime = memory.readInt32(at: start &+ 136)
        clientNumber = memory.readInt32(at: start &+ 140)
        weapon = memory.readInt32(at: start &+ 144)
        weaponState = memory.readInt32(at: start &+ 148)
        viewAngles = memory.stateVector(at: start &+ 152)
        viewHeight = memory.readInt32(at: start &+ 164)
        damageEvent = memory.readInt32(at: start &+ 168)
        damageYaw = memory.readInt32(at: start &+ 172)
        damagePitch = memory.readInt32(at: start &+ 176)
        damageCount = memory.readInt32(at: start &+ 180)
        statistics = memory.words(SIMD16<Int32>.self, at: start &+ 184)
        persistent = memory.words(SIMD16<Int32>.self, at: start &+ 248)
        powerups = memory.words(SIMD16<Int32>.self, at: start &+ 312)
        ammunition = memory.words(SIMD16<Int32>.self, at: start &+ 376)
        generic1 = memory.readInt32(at: start &+ 440)
        loopSound = memory.readInt32(at: start &+ 444)
        jumpPadEntity = memory.readInt32(at: start &+ 448)
        ping = memory.readInt32(at: start &+ 452)
        movementFrameCount = memory.readInt32(at: start &+ 456)
        jumpPadFrame = memory.readInt32(at: start &+ 460)
        entityEventSequence = memory.readInt32(at: start &+ 464)
    }
}

extension VMMemory {
    /// Returns consecutive four-byte numbers as a vector of numbers.
    ///
    /// - Parameters:
    ///   - type: The kind of vector, which says how many numbers to read.
    ///   - place: The place of the first number.
    /// - Returns: The numbers in order.
    fileprivate func words<Vector: SIMD>(_ type: Vector.Type, at place: Int32) -> Vector where Vector.Scalar == Int32 {
        var vector = Vector()
        for index in vector.indices { vector[index] = readInt32(at: place &+ Int32(index) &* 4) }
        return vector
    }
}
