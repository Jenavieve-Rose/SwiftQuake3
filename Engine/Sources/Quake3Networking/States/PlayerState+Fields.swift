// SPDX-License-Identifier: GPL-2.0-or-later

extension PlayerState {
    /// Every field but the arrays, in the order of the protocol (`playerStateFields`, `msg.c`).
    ///
    /// The ones that change most come first, because a message stops at the last that did.
    static let fields: [StateField<PlayerState>] = [
        .integer(\.commandTime, width: 32),
        .float(\.origin.x),
        .float(\.origin.y),
        .integer(\.bobCycle, width: 8),
        .float(\.velocity.x),
        .float(\.velocity.y),
        .float(\.viewAngles.y),
        .float(\.viewAngles.x),
        .signed(\.weaponTime, width: 16),
        .float(\.origin.z),
        .float(\.velocity.z),
        .integer(\.legsTimer, width: 8),
        .signed(\.movementTime, width: 16),
        .integer(\.eventSequence, width: 16),
        .integer(\.torsoAnimation, width: 8),
        .integer(\.movementDirection, width: 4),
        .integer(\.events.x, width: 8),
        .integer(\.legsAnimation, width: 8),
        .integer(\.events.y, width: 8),
        .integer(\.movementFlags, width: 16),
        .integer(\.groundEntity, width: 10),
        .integer(\.weaponState, width: 4),
        .integer(\.entityFlags, width: 16),
        .integer(\.externalEvent, width: 10),
        .integer(\.gravity, width: 16),
        .integer(\.speed, width: 16),
        .integer(\.deltaAngles.y, width: 16),
        .integer(\.externalEventParameter, width: 8),
        .signed(\.viewHeight, width: 8),
        .integer(\.damageEvent, width: 8),
        .integer(\.damageYaw, width: 8),
        .integer(\.damagePitch, width: 8),
        .integer(\.damageCount, width: 8),
        .integer(\.generic1, width: 8),
        .integer(\.movementType, width: 8),
        .integer(\.deltaAngles.x, width: 16),
        .integer(\.deltaAngles.z, width: 16),
        .integer(\.torsoTimer, width: 12),
        .integer(\.eventParameters.x, width: 8),
        .integer(\.eventParameters.y, width: 8),
        .integer(\.clientNumber, width: 8),
        .integer(\.weapon, width: 5),
        .float(\.viewAngles.z),
        .float(\.grapplePoint.x),
        .float(\.grapplePoint.y),
        .float(\.grapplePoint.z),
        .integer(\.jumpPadEntity, width: 10),
        .integer(\.loopSound, width: 16),
    ]

    /// The four arrays in the order of the protocol, each with the number of bits of an entry.
    static let arrays: [(path: any WritableKeyPath<PlayerState, SIMD16<Int32>> & Sendable, width: Int)] = [
        (\.statistics, 16), (\.persistent, 16), (\.ammunition, 16), (\.powerups, 32),
    ]
}
