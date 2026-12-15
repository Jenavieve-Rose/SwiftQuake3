// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Returns the handle at a number in a table of handles, or 0 when the number is outside it.
    ///
    /// Entity states carry model and sound numbers from the network; id indexes its tables with them
    /// unchecked.
    ///
    /// ```swift
    /// let model = Self.handle(level.gameModels, state.modelIndex)
    /// ```
    ///
    /// - Parameters:
    ///   - table: The handles.
    ///   - index: The number.
    /// - Returns: The handle, or 0.
    static func handle(_ table: [Int32], _ index: Int32) -> Int32 {
        table.indices.contains(Int(index)) ? table[Int(index)] : 0
    }

    /// Returns where a tag of a model is in its parent's frame, or the parent's origin and identity axis
    /// when the model has no such tag (`trap_R_LerpTag`).
    ///
    /// - Parameters:
    ///   - parent: The entity drawn with the model.
    ///   - model: The model that holds the tag.
    ///   - name: The tag's name, such as `tag_weapon`.
    /// - Returns: The tag's place, between the parent's two frames.
    private func lerpedTag(_ parent: RenderEntity, model: Int32, named name: String) -> TagOrientation {
        services.interpolateTag(
            of: model, from: parent.oldFrame, to: parent.frame, fraction: 1 - parent.backLerp, named: name)
            ?? .none
    }

    /// Returns the origin of a tag in the world: the parent's origin moved along each of its axes.
    ///
    /// - Parameters:
    ///   - tag: The tag's place in the parent's frame.
    ///   - parent: The parent.
    /// - Returns: The world origin.
    private static func tagOrigin(_ tag: TagOrientation, parent: RenderEntity) -> Vector3 {
        var origin = parent.origin
        for index in 0..<3 {
            origin = ClientMath.multiplyAdd(origin, tag.origin[index], ClientMath.row(parent.axis, index))
        }
        return origin
    }

    /// Places an entity on a tag of its parent's model, facing the tag's way
    /// (`CG_PositionEntityOnTag`, `cg_ents.c`).
    ///
    /// ```swift
    /// positionEntity(&torso, onTag: "tag_torso", of: legs, model: information.legsModel)
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The entity to place; its origin, axis and back-lerp are set.
    ///   - name: The tag's name.
    ///   - parent: The parent.
    ///   - model: The parent's model.
    func positionEntity(_ entity: inout RenderEntity, onTag name: String, of parent: RenderEntity, model: Int32) {
        let tag = lerpedTag(parent, model: model, named: name)
        entity.origin = Self.tagOrigin(tag, parent: parent)
        entity.axis = ClientMath.multiply(tag.axis, parent.axis)
        entity.backLerp = parent.backLerp
    }

    /// Places an entity on a tag of its parent's model, keeping its own turn relative to the tag
    /// (`CG_PositionRotatedEntityOnTag`, `cg_ents.c`).
    ///
    /// - Parameters:
    ///   - entity: The entity to place, whose axis already holds its own turn.
    ///   - name: The tag's name.
    ///   - parent: The parent.
    ///   - model: The parent's model.
    func positionRotatedEntity(
        _ entity: inout RenderEntity, onTag name: String, of parent: RenderEntity, model: Int32
    ) {
        let tag = lerpedTag(parent, model: model, named: name)
        entity.origin = Self.tagOrigin(tag, parent: parent)
        entity.axis = ClientMath.multiply(ClientMath.multiply(entity.axis, tag.axis), parent.axis)
    }

    /// Tells the sound system where an entity is, at its centre for a map model
    /// (`CG_SetEntitySoundPosition`, `cg_ents.c`).
    ///
    /// - Parameter slot: The entity's slot in ``entities``.
    func setEntitySoundPosition(slot: Int) {
        let entity = entities[slot]
        let state = entity.currentState
        var origin = entity.lerpOrigin
        if state.solid == Self.brushModelSolid, level.inlineModelMidpoints.indices.contains(Int(state.modelIndex)) {
            origin = entity.lerpOrigin + level.inlineModelMidpoints[Int(state.modelIndex)]
        }
        services.updateEntityPosition(entity: state.number, origin: origin)
    }
}
