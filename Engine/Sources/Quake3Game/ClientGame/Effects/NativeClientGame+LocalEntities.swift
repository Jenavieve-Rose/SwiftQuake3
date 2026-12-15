// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Frees every local entity (`CG_InitLocalEntities`, `cg_localents.c`).
    mutating func clearLocalEntities() { localEntities = LocalEntityPool() }

    /// Draws every local entity, oldest first, freeing those whose time is up (`CG_AddLocalEntities`).
    ///
    /// An entity made while drawing, such as a gib's blood, is newer than every other, so it is drawn in the
    /// same pass.
    ///
    /// - Throws: `EngineError` when a trace fails.
    mutating func addLocalEntities() throws(EngineError) {
        var index = localEntities.oldest
        while index != LocalEntityPool.sentinel {
            let next = localEntities.newer(than: index)
            if view.time >= localEntities[index].endTime {
                localEntities.free(index)
                index = next
                continue
            }
            switch localEntities[index].kind {
            case .mark: break
            case .spriteExplosion: addSpriteExplosion(index)
            case .explosion: addExplosion(index)
            case .fragment: try addFragment(index)
            case .moveScaleFade: addMoveScaleFade(index)
            case .fadeColour: addFadeColour(index)
            case .fallScaleFade: addFallScaleFade(index)
            case .scaleFade: addScaleFade(index)
            case .scorePlum: addScorePlum(index)
            }
            index = next
        }
    }

    /// Draws a gib or shell: one at rest sinks in its last second; a moving one flies, bounces or vanishes in
    /// a no-drop brush (`CG_AddFragment`).
    ///
    /// - Parameter index: The entity's slot.
    /// - Throws: `EngineError` when a trace fails.
    private mutating func addFragment(_ index: Int) throws(EngineError) {
        var entity = localEntities[index]
        if entity.position.motion == .stationary {
            let remaining = entity.endTime - view.time
            if remaining < Self.sinkTime {
                var drawn = entity.renderEntity
                drawn.lightingOrigin = drawn.origin
                drawn.effects |= RenderFlags.lightingOrigin
                drawn.origin.z -= 16 * (1 - Float(remaining) / Float(Self.sinkTime))
                services.addEntity(drawn)
                entity.renderEntity.lightingOrigin = drawn.lightingOrigin
                entity.renderEntity.effects = drawn.effects
                localEntities[index] = entity
            } else {
                services.addEntity(entity.renderEntity)
            }
            return
        }
        let newOrigin = entity.position.position(at: view.time)
        let trace = try clientTrace(
            from: entity.renderEntity.origin, to: newOrigin, box: Bounds(minimum: .zero, maximum: .zero), skipping: -1,
            mask: .solid)
        if trace.fraction == 1 {
            entity.renderEntity.origin = newOrigin
            if entity.flags.contains(.tumbles) {
                entity.renderEntity.axis = ClientMath.axis(of: entity.angles.position(at: view.time))
            }
            localEntities[index] = entity
            services.addEntity(entity.renderEntity)
            if entity.bounceSoundType == .blood { bloodTrail(index) }
            return
        }
        if try services.pointContents(trace.endPosition, model: 0).contains(.noDrop) {
            localEntities.free(index)
            return
        }
        try fragmentBounceMark(&entity, trace: trace)
        fragmentBounceSound(&entity, trace: trace)
        reflectVelocity(&entity, trace: trace)
        localEntities[index] = entity
        services.addEntity(entity.renderEntity)
    }

    /// Leaves a trail of falling blood behind a gib, a puff every 150 milliseconds (`CG_BloodTrail`).
    ///
    /// - Parameter index: The gib's slot. A full pool may hand the slot to a puff, which then gives the
    ///   later puffs their path, as in id.
    private mutating func bloodTrail(_ index: Int) {
        let step: Int32 = 150
        var time = step * ((view.time - view.frameTime + step) / step)
        let last = step * (view.time / step)
        while time <= last {
            let origin = localEntities[index].position.position(at: time)
            let puff = smokePuff(
                at: origin, velocity: .zero, radius: 20, colour: SIMD4(repeating: 1), duration: 2000,
                startTime: time, fadeInTime: 0, flags: [], shader: level.media.shaders.bloodTrailShader)
            localEntities[puff].kind = .fallScaleFade
            localEntities[puff].position.delta.z = 40
            time += step
        }
    }

    /// Leaves a fragment's mark where it first bounces (`CG_FragmentBounceMark`).
    ///
    /// - Parameters:
    ///   - entity: The fragment, whose mark is then cleared.
    ///   - trace: Where it hit.
    /// - Throws: `EngineError` when the mark's fragments can't be found.
    private mutating func fragmentBounceMark(_ entity: inout LocalEntity, trace: TraceResult) throws(EngineError) {
        let normal = trace.plane?.normal ?? .zero
        if entity.markType == .blood {
            let radius = 16 + (random.next() & 31)
            try impactMark(
                shader: level.media.shaders.bloodMarkShader, origin: trace.endPosition, direction: normal,
                orientation: random.fraction() * 360, colour: SIMD4(repeating: 1), isAlphaFade: true,
                radius: Float(radius), isTemporary: false)
        } else if entity.markType == .burn {
            let radius = 8 + (random.next() & 15)
            try impactMark(
                shader: level.media.shaders.burnMarkShader, origin: trace.endPosition, direction: normal,
                orientation: random.fraction() * 360, colour: SIMD4(repeating: 1), isAlphaFade: true,
                radius: Float(radius), isTemporary: false)
        }
        entity.markType = .none
    }

    /// Plays a fragment's sound where it first bounces: a gib's half the time (`CG_FragmentBounceSound`).
    ///
    /// - Parameters:
    ///   - entity: The fragment, whose sound is then cleared.
    ///   - trace: Where it hit.
    private mutating func fragmentBounceSound(_ entity: inout LocalEntity, trace: TraceResult) {
        if entity.bounceSoundType == .blood, random.next() & 1 != 0 {
            let choice = random.next() & 3
            let sounds = level.media.sounds
            let sound =
                choice == 0 ? sounds.gibBounce1Sound : choice == 1 ? sounds.gibBounce2Sound : sounds.gibBounce3Sound
            services.startSound(
                sound, at: trace.endPosition, entity: Self.worldEntity, channel: SoundChannel.automatic.rawValue)
        }
        entity.bounceSoundType = .none
    }

    /// Bounces a fragment off the surface it hit, stopping it when it lands slowly (`CG_ReflectVelocity`).
    ///
    /// - Parameters:
    ///   - entity: The fragment.
    ///   - trace: Where it hit.
    private func reflectVelocity(_ entity: inout LocalEntity, trace: TraceResult) {
        let normal = trace.plane?.normal ?? .zero
        let hitTime = Int32(truncating: Float(view.time - view.frameTime) + Float(view.frameTime) * trace.fraction)
        let velocity = entity.position.velocity(at: hitTime)
        let dot = velocity.dot(normal)
        entity.position.delta = ClientMath.multiplyAdd(velocity, -2 * dot, normal) * entity.bounceFactor
        entity.position.base = trace.endPosition
        entity.position.time = view.time
        if trace.isAllSolid
            || (normal.z > 0
                && (entity.position.delta.z < 40
                    || entity.position.delta.z < Float(-view.frameTime) * entity.position.delta.z))
        {
            entity.position.motion = .stationary
        }
    }

    /// The milliseconds a fragment at rest takes to sink out of sight (`SINK_TIME`).
    static let sinkTime: Int32 = 1000

    /// The entity number of the world (`ENTITYNUM_WORLD`).
    static let worldEntity: Int32 = 1022

    /// The entity number that means no entity (`ENTITYNUM_NONE`).
    static let noEntity: Int32 = 1023
}
