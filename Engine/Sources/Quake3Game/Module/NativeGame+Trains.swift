// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Sets up a train, which moves from one `path_corner` to the next, starting at its target a frame later
    /// (`SP_func_train`, `g_mover.c`).
    ///
    /// Its third spawn flag stops it when blocked instead of hurting what is in the way. A train without a target
    /// is freed.
    ///
    /// - Parameter number: The train.
    /// - Throws: `EngineError` when its shape can't be added or it can't be linked.
    mutating func spawnTrain(_ number: Int) throws(EngineError) {
        entities[number].state.angles = .zero
        if entities[number].spawnFlags & 4 != 0 {
            entities[number].damage = 0
        } else if entities[number].damage == 0 {
            entities[number].damage = 2
        }
        if entities[number].speed == 0 { entities[number].speed = 100 }
        if entities[number].target == nil {
            print("func_train without a target at %s\n", .string(vectorText(entities[number].shared.worldMinimums)))
            return try freeEntity(number)
        }
        try setMapModel(of: number)
        try initialiseMover(number)
        entities[number].reached = .train
        entities[number].nextThink = level.time &+ Self.frameTime
        entities[number].think = .setUpTrainTargets
    }

    /// Chains a train's corners, each to the `path_corner` it targets, then starts it at the first
    /// (`Think_SetupTrainTargets`, `g_mover.c`).
    ///
    /// A missing target is printed and leaves the train where it is.
    ///
    /// - Parameter number: The train.
    /// - Throws: `EngineError` as starting it does.
    mutating func setUpTrainTargets(_ number: Int) throws(EngineError) {
        guard let target = entities[number].target, let first = find(target, after: nil, in: \.targetName) else {
            entities[number].nextTrain = nil
            print(
                "func_train at %s with an unfound target\n",
                .string(vectorText(entities[number].shared.worldMinimums)))
            return
        }
        entities[number].nextTrain = first
        var start: Int?
        var path = first
        while path != start {
            if start == nil { start = path }
            guard let pathTarget = entities[path].target else {
                print("Train corner at %s without a target\n", .string(vectorText(entities[path].state.origin)))
                return
            }
            var next: Int?
            repeat {
                next = find(pathTarget, after: next, in: \.targetName)
                guard next != nil else {
                    print(
                        "Train corner at %s without a target path_corner\n",
                        .string(vectorText(entities[path].state.origin)))
                    return
                }
            } while next.map({ entities[$0].classname != "path_corner" }) ?? true
            guard let found = next else { return }
            entities[path].nextTrain = found
            path = found
        }
        try reachTrain(number)
    }

    /// Sends a train on from the corner it reached to the next, firing the corner's targets, at the corner's
    /// speed or its own, after the corner's wait (`Reached_Train`, `g_mover.c`).
    ///
    /// - Parameter number: The train.
    /// - Throws: `EngineError` as the targets do and when it can't be linked.
    mutating func reachTrain(_ number: Int) throws(EngineError) {
        guard let next = entities[number].nextTrain, let after = entities[next].nextTrain else { return }
        try useTargets(of: next, activator: nil)
        entities[number].nextTrain = after
        entities[number].firstPosition = entities[next].state.origin
        entities[number].secondPosition = entities[after].state.origin
        var speed = entities[next].speed != 0 ? entities[next].speed : entities[number].speed
        if speed < 1 { speed = 1 }
        let length = (entities[number].secondPosition - entities[number].firstPosition).length
        entities[number].state.position.duration = Int32(truncating: length * 1000 / speed)
        entities[number].state.loopSound = entities[next].soundLoop
        try setMoverState(of: number, to: .movingToSecond, at: level.time)
        if entities[next].wait != 0 {
            entities[number].nextThink = time(afterSeconds: entities[next].wait)
            entities[number].think = .beginMoving
            entities[number].state.position.kind = TrajectoryKind.stationary.rawValue
        }
    }

    /// Sets up a mover that stands still (`SP_func_static`, `g_mover.c`).
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when its shape can't be added or it can't be linked.
    mutating func spawnStatic(_ number: Int) throws(EngineError) {
        try setMapModel(of: number)
        try initialiseMover(number)
        entities[number].state.position.base = entities[number].state.origin
        entities[number].shared.origin = entities[number].state.origin
    }

    /// Sets up a mover that turns about its origin at `speed` degrees a second, about the vertical axis or, by
    /// its third or fourth spawn flag, the X or Y axis (`SP_func_rotating`, `g_mover.c`).
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when its shape can't be added or it can't be linked.
    mutating func spawnRotating(_ number: Int) throws(EngineError) {
        if entities[number].speed == 0 { entities[number].speed = 100 }
        entities[number].state.rotation.kind = TrajectoryKind.linear.rawValue
        let speed = entities[number].speed
        if entities[number].spawnFlags & 4 != 0 {
            entities[number].state.rotation.delta.z = speed
        } else if entities[number].spawnFlags & 8 != 0 {
            entities[number].state.rotation.delta.x = speed
        } else {
            entities[number].state.rotation.delta.y = speed
        }
        if entities[number].damage == 0 { entities[number].damage = 2 }
        try setMapModel(of: number)
        try initialiseMover(number)
        entities[number].state.position.base = entities[number].state.origin
        entities[number].shared.origin = entities[number].state.position.base
        entities[number].shared.angles = entities[number].state.rotation.base
        try services.link(handle(of: number), in: &self)
    }

    /// Sets up a mover that bobs `height` units up and down, or by its spawn flags along X or Y, once every
    /// `speed` seconds from `phase` of the way through (`SP_func_bobbing`, `g_mover.c`).
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when its shape can't be added or it can't be linked.
    mutating func spawnBobbing(_ number: Int) throws(EngineError) {
        entities[number].speed = spawnFloat("speed", default: "4")
        let height = spawnFloat("height", default: "32")
        entities[number].damage = spawnInteger("dmg", default: "2")
        let phase = spawnFloat("phase", default: "0")
        try setMapModel(of: number)
        try initialiseMover(number)
        entities[number].state.position.base = entities[number].state.origin
        entities[number].shared.origin = entities[number].state.origin
        let duration = Int32(truncating: entities[number].speed * 1000)
        entities[number].state.position.duration = duration
        entities[number].state.position.time = Int32(truncating: Float(duration) * phase)
        entities[number].state.position.kind = TrajectoryKind.sine.rawValue
        if entities[number].spawnFlags & 1 != 0 {
            entities[number].state.position.delta.x = height
        } else if entities[number].spawnFlags & 2 != 0 {
            entities[number].state.position.delta.y = height
        } else {
            entities[number].state.position.delta.z = height
        }
    }

    /// Sets up a pendulum, which swings `speed` degrees each way about its roll, at the rate of a beam as long as
    /// it hangs below its origin (`SP_func_pendulum`, `g_mover.c`).
    ///
    /// - Parameter number: The entity.
    /// - Throws: `EngineError` when its shape can't be added or it can't be linked.
    mutating func spawnPendulum(_ number: Int) throws(EngineError) {
        let speed = spawnFloat("speed", default: "30")
        entities[number].damage = spawnInteger("dmg", default: "2")
        let phase = spawnFloat("phase", default: "0")
        try setMapModel(of: number)
        let length = max(abs(entities[number].shared.minimums.z), 8)
        let frequency = 1 / (GameMath.pi * 2) * (variable(.gravity).value / (3 * length)).squareRoot()
        entities[number].state.position.duration = Int32(truncating: 1000 / frequency)
        try initialiseMover(number)
        entities[number].state.position.base = entities[number].state.origin
        entities[number].shared.origin = entities[number].state.origin
        entities[number].state.rotation.base = entities[number].state.angles
        let duration = Int32(truncating: 1000 / frequency)
        entities[number].state.rotation.duration = duration
        entities[number].state.rotation.time = Int32(truncating: Float(duration) * phase)
        entities[number].state.rotation.kind = TrajectoryKind.sine.rawValue
        entities[number].state.rotation.delta.z = speed
    }
}
