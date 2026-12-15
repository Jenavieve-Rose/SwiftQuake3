// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// The particle animations: each name, its number of frames and its height over its width
    /// (`shaderAnimNames`, `shaderAnimCounts` and `shaderAnimSTRatio`, `cg_marks.c`).
    static let particleAnimationTable: [(name: String, frameCount: Int, ratio: Float)] = [("explode1", 23, 1)]

    /// The most particles at once (`MAX_PARTICLES`).
    static let particleCapacity = 1024

    /// Removes every particle and loads the animations' frames, `explode1` to `explode23`
    /// (`CG_ClearParticles`, `cg_marks.c`).
    mutating func clearParticles() {
        particles = []
        particleAnimations = Self.particleAnimationTable.map { animation in
            (1...animation.frameCount).map { frame in shader("\(animation.name)\(frame)") }
        }
    }

    /// Starts an animated explosion particle (`CG_ParticleExplosion`, `cg_marks.c`).
    ///
    /// - Parameters:
    ///   - name: The animation's name.
    ///   - origin: Where it starts.
    ///   - velocity: How it moves, in units a second.
    ///   - duration: Its life in milliseconds; a negative one means the same life with no turn.
    ///   - startSize: Its half width at its start.
    ///   - endSize: Its half width at its end.
    /// - Throws: `EngineError.drop(_:)` when `name` is no animation's.
    mutating func particleExplosion(
        _ name: String, origin: Vector3, velocity: Vector3, duration: Int32, startSize: Int32, endSize: Int32
    ) throws(EngineError) {
        guard let animation = Self.particleAnimationTable.firstIndex(where: { $0.name.matchesIgnoringCase(name) })
        else { throw error("CG_ParticleExplosion: unknown animation string: %s\n", .string(name)) }
        if particles.count >= Self.particleCapacity { return }
        var life = duration
        var roll: Int32 = 0
        if life < 0 {
            life = -life
        } else {
            roll = Int32(truncating: random.signedFraction() * 179)
        }
        let ratio = Self.particleAnimationTable[animation].ratio
        particles.insert(
            Particle(
                time: Float(view.time), endTime: Float(view.time + life), origin: origin, velocity: velocity,
                alpha: 0.5, alphaVelocity: 0, animation: animation, shader: 0, width: Float(startSize),
                height: Float(startSize) * ratio, endWidth: Float(endSize) * ratio, endHeight: Float(endSize),
                roll: roll),
            at: 0)
    }

    /// Draws every particle, newest first, removing those whose life is over (`CG_AddParticles`).
    mutating func addParticles() {
        var kept: [Particle] = []
        for var particle in particles {
            let time = (Float(view.time) - particle.time) * 0.001
            let alpha = particle.alpha + time * particle.alphaVelocity
            if alpha <= 0 { continue }
            if Float(view.time) > particle.endTime { continue }
            let origin = particle.origin + particle.velocity * time
            drawParticle(&particle, at: origin)
            kept.append(particle)
        }
        particles = kept
    }

    /// Draws an animated particle as a square facing the view, unless the player is inside it
    /// (`CG_AddParticleToScene`, its `P_ANIM` case).
    ///
    /// - Parameters:
    ///   - particle: The particle, whose frame is set.
    ///   - origin: Where it is now.
    private mutating func drawParticle(_ particle: inout Particle, at origin: Vector3) {
        let time = Float(view.time) - particle.time
        var ratio = time / (particle.endTime - particle.time)
        if ratio >= 1 { ratio = 0.9999 }
        let width = particle.width + ratio * (particle.endWidth - particle.width)
        let height = particle.height + ratio * (particle.endHeight - particle.height)
        let playerOrigin = view.snapshot?.player.origin ?? .zero
        if playerOrigin.distance(to: origin) < width / 1.5 { return }
        let frames = particleAnimations[particle.animation]
        let frame = Int(Int32(truncating: (ratio * Float(frames.count)).rounded(.down)))
        particle.shader = frames[frame]
        var right = view.renderView.axis.left
        var up = view.renderView.axis.up
        if particle.roll != 0 {
            var angles = GameMath.angles(of: view.renderView.axis.forward)
            angles.z += Float(particle.roll)
            let vectors = GameMath.directions(of: angles)
            right = vectors.right
            up = vectors.up
        }
        var point = ClientMath.multiplyAdd(ClientMath.multiplyAdd(origin, -height, up), -width, right)
        var vertices: [PolygonVertex] = []
        let white = SIMD4<UInt8>(repeating: 255)
        vertices.append(PolygonVertex(position: point, textureCoordinates: SIMD2(0, 0), colour: white))
        point = ClientMath.multiplyAdd(point, 2 * height, up)
        vertices.append(PolygonVertex(position: point, textureCoordinates: SIMD2(0, 1), colour: white))
        point = ClientMath.multiplyAdd(point, 2 * width, right)
        vertices.append(PolygonVertex(position: point, textureCoordinates: SIMD2(1, 1), colour: white))
        point = ClientMath.multiplyAdd(point, -2 * height, up)
        vertices.append(PolygonVertex(position: point, textureCoordinates: SIMD2(1, 0), colour: white))
        if particle.shader == 0 { return }
        services.addPolygons(shader: particle.shader, vertexCount: 4, vertices: vertices, count: 1)
    }
}
