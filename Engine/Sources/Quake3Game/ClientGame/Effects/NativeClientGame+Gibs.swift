// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Throws a gib that bounces, bleeds and leaves blood where it lands (`CG_LaunchGib`, `cg_effects.c`).
    ///
    /// - Parameters:
    ///   - origin: Where it starts.
    ///   - velocity: Its speed and direction, in units a second.
    ///   - model: The gib's model.
    mutating func launchGib(from origin: Vector3, velocity: Vector3, model: Int32) {
        launchFragment(
            from: origin, velocity: velocity, model: model, life: 5000, extraLife: 3000, bounceFactor: 0.6,
            sound: .blood, mark: .blood)
    }

    /// Throws a piece of smoke from a body blown apart (`CG_LaunchExplode`, `cg_effects.c`).
    ///
    /// - Parameters:
    ///   - origin: Where it starts.
    ///   - velocity: Its speed and direction, in units a second.
    ///   - model: The piece's model.
    mutating func launchExplode(from origin: Vector3, velocity: Vector3, model: Int32) {
        launchFragment(
            from: origin, velocity: velocity, model: model, life: 10000, extraLife: 6000, bounceFactor: 0.1,
            sound: .brass, mark: .none)
    }

    /// Throws a fragment that falls under gravity, the work `CG_LaunchGib` and `CG_LaunchExplode` share.
    ///
    /// - Parameters:
    ///   - origin: Where it starts.
    ///   - velocity: Its speed and direction, in units a second.
    ///   - model: Its model.
    ///   - life: Its shortest life in milliseconds.
    ///   - extraLife: The most milliseconds at random added to `life`.
    ///   - bounceFactor: The fraction of its speed it keeps when it bounces.
    ///   - sound: The sound it makes when it first bounces.
    ///   - mark: The mark it leaves when it first bounces.
    private mutating func launchFragment(
        from origin: Vector3, velocity: Vector3, model: Int32, life: Int32, extraLife: Float, bounceFactor: Float,
        sound: LocalBounceSound, mark: LocalMarkType
    ) {
        let index = localEntities.allocate()
        var entity = localEntities[index]
        entity.kind = .fragment
        entity.startTime = view.time
        entity.endTime = Int32(truncating: Float(entity.startTime + life) + random.fraction() * extraLife)
        entity.renderEntity.origin = origin
        entity.renderEntity.axis = .identity
        entity.renderEntity.model = model
        entity.position.motion = .gravity
        entity.position.base = origin
        entity.position.delta = velocity
        entity.position.time = view.time
        entity.bounceFactor = bounceFactor
        entity.bounceSoundType = sound
        entity.markType = mark
        localEntities[index] = entity
    }

    /// Throws a dead player's gibs, when `cg_blood` is on: a skull or brain, then with `cg_gibs` the rest
    /// (`CG_GibPlayer`, `cg_effects.c`).
    ///
    /// - Parameter origin: The player's origin.
    mutating func gibPlayer(at origin: Vector3) {
        if variable(.blood).integer == 0 { return }
        let models = level.media.models
        var velocity = gibVelocity()
        launchGib(from: origin, velocity: velocity, model: random.next() & 1 != 0 ? models.gibSkull : models.gibBrain)
        if variable(.gibs).integer == 0 { return }
        let rest = [
            models.gibAbdomen, models.gibArm, models.gibChest, models.gibFist, models.gibFoot, models.gibForearm,
            models.gibIntestine, models.gibLeg, models.gibLeg,
        ]
        for model in rest {
            velocity = gibVelocity()
            launchGib(from: origin, velocity: velocity, model: model)
        }
    }

    /// Returns a gib's random velocity (`GIB_VELOCITY` 250 across, `GIB_JUMP` 250 up).
    ///
    /// - Returns: The velocity, in units a second.
    private mutating func gibVelocity() -> Vector3 {
        let x = random.signedFraction() * 250
        let y = random.signedFraction() * 250
        let z = 250 + random.signedFraction() * 250
        return Vector3(x, y, z)
    }

    /// Throws five pieces of smoke from a body blown apart, when `cg_blood` is on (`CG_BigExplode`).
    ///
    /// - Parameter origin: The body's origin.
    mutating func bigExplode(at origin: Vector3) {
        if variable(.blood).integer == 0 { return }
        for spread: Float in [1, 1, 1.5, 2, 2.5] {
            // `EXP_VELOCITY` is 100 and `EXP_JUMP` 150; the spread multiplies after, as in id's order.
            let x = random.signedFraction() * 100 * spread
            let y = random.signedFraction() * 100 * spread
            let z = 150 + random.signedFraction() * 100
            launchExplode(from: origin, velocity: Vector3(x, y, z), model: level.media.models.smokeShellModel)
        }
    }
}
