// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Game
import simd

/// One mesh entity of a view that casts a shadow-mapped shadow under `cg_shadows 4` (doc D-22).
///
/// ``ViewFrontEnd`` notes one for each mesh entity that would have cast id's stencil shadow, once it is lit; when
/// the view's entities are all added, ``ViewFrontEnd/planModelShadows()`` groups them into ``ModelShadow``s.
///
/// ```swift
/// shadowCandidates.append(ModelShadowCandidate(entity: number, group: nil, centre: centre, radius: 40, light: up))
/// ```
struct ModelShadowCandidate: Sendable {
    /// The entity's number in the view.
    var entity: Int

    /// The lighting origin the entity shares with the other parts of its model, or `nil` when it is lit at its own
    /// origin and so casts alone.
    var group: Vector3?

    /// The centre of the sphere around the entity's frames, in world units.
    var centre: Vector3

    /// The radius of that sphere, in world units.
    var radius: Float

    /// The direction the entity's light comes from, in world space.
    var light: Vector3
}

extension ViewFrontEnd {
    /// Notes a lit mesh entity as a caster of a shadow-mapped shadow.
    ///
    /// The sphere holds both frames the entity is between, as `R_CullModel` tests them. The entity's light
    /// (``entityLights``) has its direction in the entity's own space, as id kept it; it is turned back into world
    /// space here.
    ///
    /// - Parameters:
    ///   - model: The level of detail being drawn.
    ///   - number: The entity's number in ``viewEntities``, already lit.
    mutating func noteShadowCaster(_ model: MD3Model, entity number: Int) {
        guard let light = entityLights[number] else { return }
        let entity = viewEntities[number]
        let new = model.frames[Int(entity.frame)]
        let old = model.frames[Int(entity.oldFrame)]
        let newCentre = orientation.worldPoint(new.centre)
        let oldCentre = orientation.worldPoint(old.centre)
        let centre = (newCentre + oldCentre) / 2
        let radius = max(new.radius, old.radius) + simd_distance(newCentre, oldCentre) / 2
        let local = light.direction
        let axis = entity.axis
        let world = axis.forward * local.x + axis.left * local.y + axis.up * local.z
        let shares = entity.effects & Self.lightingOriginFlag != 0
        shadowCandidates.append(
            ModelShadowCandidate(
                entity: number, group: shares ? entity.lightingOrigin : nil, centre: centre, radius: radius,
                light: world))
    }

    /// Returns the view's model shadows: one for each group of casters, the nearest ``ModelShadow/maximumCount``
    /// within ``ModelShadow/maximumDistance`` of the viewer.
    ///
    /// Entities lit at the same lighting origin are one group, as a player's legs, torso, head and gun are; the
    /// group's sphere holds every member's, and its light is its first member's, which they share.
    ///
    /// - Returns: The shadows, nearest first, with each entity's shadow.
    func planModelShadows() -> ModelShadowList {
        var groups: [(members: [ModelShadowCandidate], key: Vector3?)] = []
        for candidate in shadowCandidates {
            if let key = candidate.group, let index = groups.firstIndex(where: { $0.key == key }) {
                groups[index].members.append(candidate)
            } else {
                groups.append(([candidate], candidate.group))
            }
        }
        let eye = parameters.origin
        var shadows: [(shadow: ModelShadow, members: [ModelShadowCandidate], distance: Float)] = []
        for group in groups {
            var box = Bounds.empty
            for member in group.members {
                box.insert(member.centre - Vector3(repeating: member.radius))
                box.insert(member.centre + Vector3(repeating: member.radius))
            }
            let centre = (box.minimum + box.maximum) / 2
            let radius = group.members.map { simd_distance($0.centre, centre) + $0.radius }.max() ?? 0
            let distance = simd_distance(centre, eye)
            guard distance <= ModelShadow.maximumDistance, let first = group.members.first else { continue }
            shadows.append(
                (ModelShadow(centre: centre, radius: radius, lightDirection: first.light), group.members, distance))
        }
        shadows.sort { $0.distance < $1.distance }
        var list = ModelShadowList()
        list.slots = Array(repeating: -1, count: viewEntities.count)
        for (slot, shadow) in shadows.prefix(ModelShadow.maximumCount).enumerated() {
            list.shadows.append(shadow.shadow)
            for member in shadow.members { list.slots[member.entity] = slot }
        }
        return list
    }
}
