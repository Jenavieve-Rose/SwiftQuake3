// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3TestSupport

@testable import Quake3MetalRenderer

extension WorldReplay {
    /// Runs a mesh model step, as `Reference/id/assets_meshes.c` does.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows: a handle, a tag, a box, or the blended points of the last view's model surfaces.
    /// - Throws: When the material registry is missing.
    mutating func runMesh(_ step: ReferenceTrace.Step) throws -> [[String]] {
        guard var registry = materials.registry else { return [] }
        var notices: [ConsoleNotice] = []
        var rows: [[String]] = []
        do {
            switch step.verb {
            case "registermodel":
                rows = [["model", "\(try model(step.field(0), registry: &registry, notices: &notices))"]]
            case "registerskin":
                rows = [["skin", "\(try skin(step.field(0), registry: &registry, notices: &notices))"]]
            case "addmodel":
                try scene.add(try modelEntity(step, registry: &registry, notices: &notices))
            case "lerptag":
                let handle = try model(step.field(0), registry: &registry, notices: &notices)
                rows = [tagRow(handle, step)]
            case "modelbounds":
                let handle = try model(step.field(0), registry: &registry, notices: &notices)
                let bounds = modelBounds(handle)
                rows = [["modelbounds", "\(WorldRows.spaced(bounds.minimum)) \(WorldRows.spaced(bounds.maximum))"]]
            case "meshpoints": rows = meshPointRows()
            default: break
            }
        } catch {
            guard case .drop(let message) = error else { throw error }
            rows.append(["error", message])
        }
        let printed = MaterialReplay.printed(registry.takeNotices() + notices)
        materials.registry = registry
        return printed + rows
    }

    /// Returns a model's handle, registering it, `-` being 0.
    ///
    /// - Parameters:
    ///   - name: The model's name.
    ///   - registry: The registry its materials are found in.
    ///   - notices: Where messages are added.
    /// - Returns: The handle.
    /// - Throws: `EngineError` when a material can't be made.
    mutating func model(_ name: String, registry: inout MaterialRegistry, notices: inout [ConsoleNotice])
        throws(EngineError) -> Int32
    {
        guard name != "-" else { return 0 }
        let files = materials.assets.files
        return try models.register(
            name, loading: { path throws(MalformedDataError) in try files.contents(of: path) },
            materials: &registry, notices: &notices)
    }

    /// Returns a skin's handle, registering it, `-` being 0.
    ///
    /// - Parameters:
    ///   - name: The skin's name.
    ///   - registry: The registry its materials are found in.
    ///   - notices: Where messages are added.
    /// - Returns: The handle.
    /// - Throws: `EngineError` when a material can't be made.
    private mutating func skin(_ name: String, registry: inout MaterialRegistry, notices: inout [ConsoleNotice])
        throws(EngineError) -> Int32
    {
        guard name != "-" else { return 0 }
        let files = materials.assets.files
        return try models.skins.register(
            name, loading: { path throws(MalformedDataError) in try files.contents(of: path) },
            materials: &registry, notices: &notices)
    }

    /// Makes a model entity from an `addmodel` step, registering its model, skin and material in that order.
    ///
    /// - Parameters:
    ///   - step: The step: model, skin, material, origin, angles, frames, back lerp, flags and skin number.
    ///   - registry: The registry.
    ///   - notices: Where messages are added.
    /// - Returns: The entity.
    /// - Throws: `EngineError` when a material can't be made.
    private mutating func modelEntity(
        _ step: ReferenceTrace.Step, registry: inout MaterialRegistry, notices: inout [ConsoleNotice]
    ) throws(EngineError) -> RenderEntity {
        var entity = RenderEntity()
        entity.type = 0
        entity.model = try model(step.field(0), registry: &registry, notices: &notices)
        entity.customSkin = try skin(step.field(1), registry: &registry, notices: &notices)
        entity.customShader = step.field(2) == "-" ? 0 : Int32(try registry.register(step.field(2)).rawValue)
        entity.origin = Self.vector(step, at: 3)
        entity.oldOrigin = entity.origin
        let angles = Self.vector(step, at: 6)
        entity.axis = Axis(Angles(pitch: angles.x, yaw: angles.y, roll: angles.z))
        entity.frame = Int32(step.number(9))
        entity.oldFrame = Int32(step.number(10))
        entity.backLerp = Self.float(step, 11)
        entity.effects = Int32(step.number(12))
        entity.skinNumber = Int32(step.number(13))
        entity.shaderColour = SIMD4(repeating: 255)
        return entity
    }

    /// Returns the row of a `lerptag` step: whether the tag was found, its origin and its axes.
    ///
    /// - Parameters:
    ///   - handle: The model's handle.
    ///   - step: The step: model, start and end frames, fraction and tag name.
    /// - Returns: The row.
    private func tagRow(_ handle: Int32, _ step: ReferenceTrace.Step) -> [String] {
        let tag =
            models.mesh(handle)?.interpolatedTag(
                step.field(4), from: step.number(1), to: step.number(2), fraction: Self.float(step, 3))
            ?? (.zero, .identity, false)
        let axis = tag.axis
        return [
            "lerptag",
            "\(tag.isFound ? 1 : 0) "
                + [tag.origin, axis.forward, axis.left, axis.up].map(WorldRows.spaced).joined(separator: " "),
        ]
    }

    /// Returns a model's box, as `R_ModelBounds` does.
    ///
    /// - Parameter handle: The model's handle.
    /// - Returns: The box.
    private func modelBounds(_ handle: Int32) -> Bounds {
        switch models[handle] {
        case .brush(let index): world?.submodels[index].bounds ?? Bounds(minimum: .zero, maximum: .zero)
        case .mesh(let index): models.meshes[index].finest.frames[0].bounds
        case .bad: Bounds(minimum: .zero, maximum: .zero)
        }
    }

    /// Returns a row for each model surface of the last view: its entity, model, level and surface, the entity's
    /// frames, and checksums of the blended positions, normals and texture coordinates.
    ///
    /// - Returns: The rows.
    private func meshPointRows() -> [[String]] {
        guard let view = lastView else { return [] }
        var rows: [[String]] = []
        for surface in frontEnd.drawSurfaces[view.draws] {
            guard case .mesh(let model, let level, let index) = surface.source, let mesh = models.mesh(Int32(model))
            else { continue }
            let entity = view.entities[surface.key.entity]
            let drawn = mesh.levels[level].surfaces[index]
            let points = MeshPoints(drawn, entity: entity)
            let coordinates = drawn.textureCoordinates.flatMap { [$0.x, $0.y] }
            let fields: [String] = [
                "\(surface.key.entity) \(model) \(ViewRows.meshLevel(model, level, models)) \(index)",
                "\(entity.frame) \(entity.oldFrame) \(drawn.vertexCount)",
                Self.checksum(points.positions.flatMap { [$0.x, $0.y, $0.z] }),
                Self.checksum(points.normals.flatMap { [$0.x, $0.y, $0.z] }), Self.checksum(coordinates),
            ]
            rows.append(["meshpoints", fields.joined(separator: " ")])
        }
        return rows
    }

    /// Returns id's block checksum of floats as they lie in memory, in eight hexadecimal digits.
    ///
    /// - Parameter values: The floats.
    /// - Returns: The checksum.
    private static func checksum(_ values: [Float]) -> String {
        let bytes = values.flatMap { value in
            let bits = value.bitPattern
            return [UInt8(bits & 255), UInt8(bits >> 8 & 255), UInt8(bits >> 16 & 255), UInt8(bits >> 24)]
        }
        return BlockChecksum.checksum(of: bytes).eightHexadecimalDigits
    }
}
