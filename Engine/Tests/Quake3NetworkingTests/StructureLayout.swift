// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Networking

/// One 32-bit word of a state as id's C compiler lays it out, for reading captures.
///
/// These lists follow the structures in `q_shared.h`, not the order of the protocol, so they check the port's field
/// tables without using them.
enum StructureWord<State>: Sendable {
    /// An integer.
    case integer(any WritableKeyPath<State, Int32> & Sendable)

    /// A float.
    case float(any WritableKeyPath<State, Float> & Sendable)

    /// Returns the word's bits.
    ///
    /// - Parameter state: The state.
    /// - Returns: The bits.
    func bits(of state: State) -> UInt32 {
        switch self {
        case .integer(let path): UInt32(bitPattern: state[keyPath: path])
        case .float(let path): state[keyPath: path].bitPattern
        }
    }

    /// Changes the word.
    ///
    /// - Parameters:
    ///   - bits: The new bits.
    ///   - state: The state to change.
    func set(_ bits: UInt32, in state: inout State) {
        switch self {
        case .integer(let path): state[keyPath: path] = Int32(bitPattern: bits)
        case .float(let path): state[keyPath: path] = Float(bitPattern: bits)
        }
    }
}

/// The words of id's structures, and the captures' way of writing them.
///
/// It has no cases because it is never instantiated.
enum StructureLayout {
    /// The words of `entityState_t`.
    static let entity: [StructureWord<EntityState>] = [
        .integer(\.number),
        .integer(\.entityType),
        .integer(\.entityFlags),
        .integer(\.position.kind),
        .integer(\.position.time),
        .integer(\.position.duration),
        .float(\.position.base.x),
        .float(\.position.base.y),
        .float(\.position.base.z),
        .float(\.position.delta.x),
        .float(\.position.delta.y),
        .float(\.position.delta.z),
        .integer(\.rotation.kind),
        .integer(\.rotation.time),
        .integer(\.rotation.duration),
        .float(\.rotation.base.x),
        .float(\.rotation.base.y),
        .float(\.rotation.base.z),
        .float(\.rotation.delta.x),
        .float(\.rotation.delta.y),
        .float(\.rotation.delta.z),
        .integer(\.time),
        .integer(\.time2),
        .float(\.origin.x),
        .float(\.origin.y),
        .float(\.origin.z),
        .float(\.origin2.x),
        .float(\.origin2.y),
        .float(\.origin2.z),
        .float(\.angles.x),
        .float(\.angles.y),
        .float(\.angles.z),
        .float(\.angles2.x),
        .float(\.angles2.y),
        .float(\.angles2.z),
        .integer(\.otherEntity),
        .integer(\.otherEntity2),
        .integer(\.groundEntity),
        .integer(\.constantLight),
        .integer(\.loopSound),
        .integer(\.modelIndex),
        .integer(\.modelIndex2),
        .integer(\.clientNumber),
        .integer(\.frame),
        .integer(\.solid),
        .integer(\.event),
        .integer(\.eventParameter),
        .integer(\.powerups),
        .integer(\.weapon),
        .integer(\.legsAnimation),
        .integer(\.torsoAnimation),
        .integer(\.generic1),
    ]

    /// The words of `playerState_t`.
    static let player: [StructureWord<PlayerState>] =
        [
            .integer(\.commandTime),
            .integer(\.movementType),
            .integer(\.bobCycle),
            .integer(\.movementFlags),
            .integer(\.movementTime),
            .float(\.origin.x),
            .float(\.origin.y),
            .float(\.origin.z),
            .float(\.velocity.x),
            .float(\.velocity.y),
            .float(\.velocity.z),
            .integer(\.weaponTime),
            .integer(\.gravity),
            .integer(\.speed),
            .integer(\.deltaAngles.x),
            .integer(\.deltaAngles.y),
            .integer(\.deltaAngles.z),
            .integer(\.groundEntity),
            .integer(\.legsTimer),
            .integer(\.legsAnimation),
            .integer(\.torsoTimer),
            .integer(\.torsoAnimation),
            .integer(\.movementDirection),
            .float(\.grapplePoint.x),
            .float(\.grapplePoint.y),
            .float(\.grapplePoint.z),
            .integer(\.entityFlags),
            .integer(\.eventSequence),
            .integer(\.events.x),
            .integer(\.events.y),
            .integer(\.eventParameters.x),
            .integer(\.eventParameters.y),
            .integer(\.externalEvent),
            .integer(\.externalEventParameter),
            .integer(\.externalEventTime),
            .integer(\.clientNumber),
            .integer(\.weapon),
            .integer(\.weaponState),
            .float(\.viewAngles.x),
            .float(\.viewAngles.y),
            .float(\.viewAngles.z),
            .integer(\.viewHeight),
            .integer(\.damageEvent),
            .integer(\.damageYaw),
            .integer(\.damagePitch),
            .integer(\.damageCount),
        ] + (0..<16).map { .integer(\.statistics[$0]) } + (0..<16).map { .integer(\.persistent[$0]) }
        + (0..<16).map { .integer(\.powerups[$0]) } + (0..<16).map { .integer(\.ammunition[$0]) } + [
            .integer(\.generic1),
            .integer(\.loopSound),
            .integer(\.jumpPadEntity),
            .integer(\.ping),
            .integer(\.movementFrameCount),
            .integer(\.jumpPadFrame),
            .integer(\.entityEventSequence),
        ]

    /// Returns a state from a capture's list of the words that aren't zero, such as `0=3ff 4=1`.
    ///
    /// - Parameters:
    ///   - text: The list: an index and a hexadecimal value for each word.
    ///   - layout: The structure's words.
    ///   - empty: A state of zeros.
    /// - Returns: The state.
    static func state<State>(_ text: String, layout: [StructureWord<State>], empty: State) -> State {
        var state = empty
        for word in text.split(separator: " ") {
            let parts = word.split(separator: "=")
            guard parts.count == 2, let index = Int(parts[0]), let bits = UInt32(parts[1], radix: 16) else { continue }
            layout[index].set(bits, in: &state)
        }
        return state
    }

    /// Returns a capture's list of the words that aren't zero.
    ///
    /// - Parameters:
    ///   - state: The state.
    ///   - layout: The structure's words.
    /// - Returns: The list.
    static func text<State>(of state: State, layout: [StructureWord<State>]) -> String {
        layout.enumerated().compactMap { index, word in
            let bits = word.bits(of: state)
            return bits == 0 ? nil : "\(index)=\(String(bits, radix: 16))"
        }.joined(separator: " ")
    }
}
