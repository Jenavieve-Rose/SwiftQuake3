// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The words of id's C structures for the states, in their field order (`entityState_t`, `playerState_t`,
/// `q_shared.h`).
///
/// The client copies states into a module's memory as these bytes (`CL_GetSnapshot`, `cl_cgame.c`), and checksums
/// its snapshots over them as id's client keeps them. Every field is a 4-byte little-endian word; a float keeps
/// its bits.
///
/// ```swift
/// let bytes = state.layoutBytes
/// let same = EntityState(layoutBytes: bytes)
/// ```
extension EntityState {
    /// The size of `entityState_t`, in bytes.
    public static let layoutSize = 208

    /// The state as the bytes of `entityState_t`.
    public var layoutBytes: [UInt8] {
        var words = [number, entityType, entityFlags].map { UInt32(bitPattern: $0) }
        words += position.layoutWords + rotation.layoutWords
        words += [UInt32(bitPattern: time), UInt32(bitPattern: time2)]
        words += [origin, origin2, angles, angles2].flatMap(\.layoutWords)
        words += [
            otherEntity, otherEntity2, groundEntity, constantLight, loopSound, modelIndex, modelIndex2, clientNumber,
            frame, solid, event, eventParameter, powerups, weapon, legsAnimation, torsoAnimation, generic1,
        ].map { UInt32(bitPattern: $0) }
        return words.layoutBytes
    }

    /// Creates a state from the bytes of `entityState_t`.
    ///
    /// - Parameter bytes: The structure's 208 bytes; missing ones read as zero.
    public init(layoutBytes bytes: [UInt8]) {
        var words = LayoutWords(bytes)
        self.init(number: words.integer())
        entityType = words.integer()
        entityFlags = words.integer()
        position = words.trajectory()
        rotation = words.trajectory()
        time = words.integer()
        time2 = words.integer()
        origin = words.vector()
        origin2 = words.vector()
        angles = words.vector()
        angles2 = words.vector()
        otherEntity = words.integer()
        otherEntity2 = words.integer()
        groundEntity = words.integer()
        constantLight = words.integer()
        loopSound = words.integer()
        modelIndex = words.integer()
        modelIndex2 = words.integer()
        clientNumber = words.integer()
        frame = words.integer()
        solid = words.integer()
        event = words.integer()
        eventParameter = words.integer()
        powerups = words.integer()
        weapon = words.integer()
        legsAnimation = words.integer()
        torsoAnimation = words.integer()
        generic1 = words.integer()
    }
}

extension PlayerState {
    /// The size of `playerState_t`, in bytes.
    public static let layoutSize = 468

    /// The state as the bytes of `playerState_t`.
    public var layoutBytes: [UInt8] {
        func integers(_ values: [Int32]) -> [UInt32] { values.map { UInt32(bitPattern: $0) } }
        func array<Vector: SIMD>(_ vector: Vector) -> [UInt32] where Vector.Scalar == Int32 {
            vector.indices.map { UInt32(bitPattern: vector[$0]) }
        }
        var words = integers([commandTime, movementType, bobCycle, movementFlags, movementTime])
        words += origin.layoutWords + velocity.layoutWords
        words += integers([weaponTime, gravity, speed]) + array(deltaAngles)
        words += integers([groundEntity, legsTimer, legsAnimation, torsoTimer, torsoAnimation, movementDirection])
        words += grapplePoint.layoutWords
        words += integers([entityFlags, eventSequence]) + array(events) + array(eventParameters)
        words += integers([
            externalEvent, externalEventParameter, externalEventTime, clientNumber, weapon, weaponState,
        ])
        words += viewAngles.layoutWords
        words += integers([viewHeight, damageEvent, damageYaw, damagePitch, damageCount])
        words += array(statistics) + array(persistent) + array(powerups) + array(ammunition)
        words += integers([
            generic1, loopSound, jumpPadEntity, ping, movementFrameCount, jumpPadFrame, entityEventSequence,
        ])
        return words.layoutBytes
    }

    /// Creates a state from the bytes of `playerState_t`.
    ///
    /// - Parameter bytes: The structure's 468 bytes; missing ones read as zero.
    public init(layoutBytes bytes: [UInt8]) {
        var words = LayoutWords(bytes)
        self.init()
        commandTime = words.integer()
        movementType = words.integer()
        bobCycle = words.integer()
        movementFlags = words.integer()
        movementTime = words.integer()
        origin = words.vector()
        velocity = words.vector()
        weaponTime = words.integer()
        gravity = words.integer()
        speed = words.integer()
        deltaAngles = words.integers(SIMD3<Int32>.self)
        groundEntity = words.integer()
        legsTimer = words.integer()
        legsAnimation = words.integer()
        torsoTimer = words.integer()
        torsoAnimation = words.integer()
        movementDirection = words.integer()
        grapplePoint = words.vector()
        entityFlags = words.integer()
        eventSequence = words.integer()
        events = words.integers(SIMD2<Int32>.self)
        eventParameters = words.integers(SIMD2<Int32>.self)
        externalEvent = words.integer()
        externalEventParameter = words.integer()
        externalEventTime = words.integer()
        clientNumber = words.integer()
        weapon = words.integer()
        weaponState = words.integer()
        viewAngles = words.vector()
        viewHeight = words.integer()
        damageEvent = words.integer()
        damageYaw = words.integer()
        damagePitch = words.integer()
        damageCount = words.integer()
        statistics = words.integers(SIMD16<Int32>.self)
        persistent = words.integers(SIMD16<Int32>.self)
        powerups = words.integers(SIMD16<Int32>.self)
        ammunition = words.integers(SIMD16<Int32>.self)
        generic1 = words.integer()
        loopSound = words.integer()
        jumpPadEntity = words.integer()
        ping = words.integer()
        movementFrameCount = words.integer()
        jumpPadFrame = words.integer()
        entityEventSequence = words.integer()
    }
}

extension UserCommand {
    /// The size of `usercmd_t`, in bytes.
    public static let layoutSize = 24

    /// The command as the bytes of `usercmd_t`: the time, the three angles and the buttons as words, then the
    /// weapon and the three moves as one byte each.
    public var layoutBytes: [UInt8] {
        let words = [serverTime, angles.x, angles.y, angles.z, buttons].map { UInt32(bitPattern: $0) }
        return words.layoutBytes + [
            weapon, UInt8(bitPattern: forward), UInt8(bitPattern: right), UInt8(bitPattern: up),
        ]
    }
}

extension Trajectory {
    /// The trajectory as the nine words of `trajectory_t`.
    var layoutWords: [UInt32] {
        [UInt32(bitPattern: kind), UInt32(bitPattern: time), UInt32(bitPattern: duration)] + base.layoutWords
            + delta.layoutWords
    }
}

extension SIMD3<Float> {
    /// The vector as three words of float bits.
    var layoutWords: [UInt32] { [x.bitPattern, y.bitPattern, z.bitPattern] }
}

extension [UInt32] {
    /// The words as little-endian bytes.
    var layoutBytes: [UInt8] {
        flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8 & 0xff), UInt8($0 >> 16 & 0xff), UInt8($0 >> 24)] }
    }
}

/// A reader of the words of a C structure, used by the states' `init(layoutBytes:)`.
struct LayoutWords {
    /// The structure's bytes.
    private let bytes: [UInt8]

    /// The offset of the next word.
    private var offset = 0

    /// Creates a reader at the first word.
    ///
    /// - Parameter bytes: The structure's bytes.
    init(_ bytes: [UInt8]) { self.bytes = bytes }

    /// Reads the next word as a signed integer, zero past the end.
    ///
    /// - Returns: The integer.
    mutating func integer() -> Int32 {
        defer { offset += 4 }
        guard offset + 4 <= bytes.count else { return 0 }
        return Int32(
            bitPattern: UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24)
    }

    /// Reads the next three words as a vector of float bits.
    ///
    /// - Returns: The vector.
    mutating func vector() -> Vector3 {
        let x = Float(bitPattern: UInt32(bitPattern: integer()))
        let y = Float(bitPattern: UInt32(bitPattern: integer()))
        return Vector3(x, y, Float(bitPattern: UInt32(bitPattern: integer())))
    }

    /// Reads the next words as integers.
    ///
    /// - Parameter type: The SIMD type, whose width is the number of words.
    /// - Returns: The integers.
    mutating func integers<Vector: SIMD>(_ type: Vector.Type) -> Vector where Vector.Scalar == Int32 {
        var vector = Vector()
        for index in vector.indices { vector[index] = integer() }
        return vector
    }

    /// Reads the next nine words as a trajectory.
    ///
    /// - Returns: The trajectory.
    mutating func trajectory() -> Trajectory {
        var trajectory = Trajectory()
        trajectory.kind = integer()
        trajectory.time = integer()
        trajectory.duration = integer()
        trajectory.base = vector()
        trajectory.delta = vector()
        return trajectory
    }
}
