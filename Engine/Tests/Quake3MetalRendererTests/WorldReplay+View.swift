// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3TestSupport

@testable import Quake3MetalRenderer

extension WorldReplay {
    /// The screen height the capture sets in `worldinit`, by which viewports count from the bottom.
    static let screenHeight: Int32 = 480

    /// Runs a scene or view step, as `Reference/id/assets_view.c` does.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows: a view's parameters, visible leaves and sorted surfaces, or a light sample.
    /// - Throws: When the material registry is missing.
    mutating func runView(_ step: ReferenceTrace.Step) throws -> [[String]] {
        guard var registry = materials.registry else { return [] }
        defer { materials.registry = registry }
        var rows: [[String]] = []
        do {
            switch step.verb {
            case "newframe":
                scene.beginFrame()
                frontEnd.beginFrame()
            case "clearscene": scene.clearScene()
            case "addentity":
                var notices: [ConsoleNotice] = []
                try scene.add(try entity(step, registry: &registry, notices: &notices))
                frontEnd.notices += notices
            case "sprites": try addSprites(step, registry: &registry)
            case "light":
                scene.add(
                    DynamicLight(
                        origin: Self.vector(step, at: 0), radius: Self.float(step, 3),
                        colour: Self.vector(step, at: 4), isAdditive: step.number(7) != 0))
            case "lights": addLights(step)
            case "poly": try addSquare(step, registry: &registry)
            case "renderview": rows = try renderView(step, registry: registry)
            case "lightpoint": rows = [lightPoint(Self.vector(step, at: 0))]
            case "entitylight": rows = entityLight(step, registry: registry)
            default: break
            }
        } catch {
            guard case .drop(let message) = error else { throw error }
            rows.append(["error", message])
        }
        return MaterialReplay.printed(registry.takeNotices() + frontEnd.takeNotices()) + rows
    }

    /// Returns the material handle a step names, `-` being 0 (`RE_RegisterShader`).
    ///
    /// - Parameters:
    ///   - name: The material's name.
    ///   - registry: The registry.
    /// - Returns: The handle.
    /// - Throws: `EngineError` when registering fails.
    private func shader(_ name: String, registry: inout MaterialRegistry) throws(EngineError) -> Int32 {
        name == "-" ? 0 : Int32(try registry.register(name).rawValue)
    }

    /// Makes an entity from an `addentity` step.
    ///
    /// - Parameters:
    ///   - step: The step: kind, model, material, origin, angles, flags and radius.
    ///   - registry: The registry.
    ///   - notices: Where messages from registering its model are added.
    /// - Returns: The entity.
    /// - Throws: `EngineError` when its model or material cannot be registered.
    private mutating func entity(
        _ step: ReferenceTrace.Step, registry: inout MaterialRegistry, notices: inout [ConsoleNotice]
    ) throws(EngineError) -> RenderEntity {
        var entity = RenderEntity()
        entity.type = Int32(step.number(0))
        entity.model = try model(step.field(1), registry: &registry, notices: &notices)
        entity.customShader = try shader(step.field(2), registry: &registry)
        entity.origin = Self.vector(step, at: 3)
        entity.oldOrigin = entity.origin
        let angles = Self.vector(step, at: 6)
        entity.axis = Axis(Angles(pitch: angles.x, yaw: angles.y, roll: angles.z))
        entity.effects = Int32(step.number(9))
        entity.radius = Self.float(step, 10)
        return entity
    }

    /// Adds sprites in rows of 32 from a corner.
    ///
    /// - Parameters:
    ///   - step: The step: count, material, corner and spacing.
    ///   - registry: The registry.
    /// - Throws: `EngineError` when the material cannot be registered or the frame refuses a sprite.
    private mutating func addSprites(_ step: ReferenceTrace.Step, registry: inout MaterialRegistry) throws(EngineError)
    {
        let corner = Self.vector(step, at: 2)
        let spacing = Self.float(step, 5)
        for index in 0..<step.number(0) {
            var sprite = RenderEntity()
            sprite.type = 2
            sprite.customShader = try shader(step.field(1), registry: &registry)
            sprite.origin = corner + Vector3(Float(index % 32) * spacing, Float(index / 32) * spacing, 0)
            sprite.radius = 8
            sprite.axis = .identity
            try scene.add(sprite)
        }
    }

    /// Adds lights in rows of 8 from a corner, orange, every other one additive.
    ///
    /// - Parameter step: The step: count, corner, spacing and intensity.
    private mutating func addLights(_ step: ReferenceTrace.Step) {
        let corner = Self.vector(step, at: 1)
        let spacing = Self.float(step, 4)
        for index in 0..<step.number(0) {
            scene.add(
                DynamicLight(
                    origin: corner + Vector3(Float(index % 8) * spacing, Float(index / 8) * spacing, 0),
                    radius: Self.float(step, 5), colour: Vector3(1, 0.5, 0.25), isAdditive: index & 1 != 0))
        }
    }

    /// Adds a square polygon facing up.
    ///
    /// - Parameters:
    ///   - step: The step: material, centre and half its side.
    ///   - registry: The registry.
    /// - Throws: `EngineError` when the material cannot be registered.
    private mutating func addSquare(_ step: ReferenceTrace.Step, registry: inout MaterialRegistry) throws(EngineError) {
        let centre = Self.vector(step, at: 1)
        let size = Self.float(step, 4)
        let corners = (0..<4).map { index in
            let right = index == 1 || index == 2
            let far = index >= 2
            return PolygonVertex(
                position: centre + Vector3(right ? size : -size, far ? size : -size, 0),
                textureCoordinates: SIMD2(right ? 1 : 0, far ? 1 : 0), colour: SIMD4(repeating: 255))
        }
        let material = try shader(step.field(0), registry: &registry)
        let notices = scene.addPolygons(material: material, vertexCount: 4, vertices: corners, fogs: world?.fogs ?? [])
        frontEnd.notices += notices
    }

    /// Renders a view and returns its rows.
    ///
    /// - Parameters:
    ///   - step: The step: origin, angles, fields of view, size, time and area mask in hexadecimal.
    ///   - registry: The registry.
    /// - Returns: The view's parameters, visible leaves and sorted draw surfaces.
    /// - Throws: `EngineError.drop` as the front end does.
    private mutating func renderView(_ step: ReferenceTrace.Step, registry: MaterialRegistry) throws(EngineError)
        -> [[String]]
    {
        var view = RenderView()
        view.origin = Self.vector(step, at: 0)
        let angles = Self.vector(step, at: 3)
        view.axis = Axis(Angles(pitch: angles.x, yaw: angles.y, roll: angles.z))
        view.horizontalFieldOfView = Self.float(step, 6)
        view.verticalFieldOfView = Self.float(step, 7)
        view.width = Int32(step.number(8))
        view.height = Int32(step.number(9))
        view.time = Int32(step.number(10))
        let mask = Array(step.field(11).utf8)
        for index in 0..<min(mask.count / 2, 32) {
            view.areaMask[index] =
                UInt8(String(decoding: mask[index * 2..<index * 2 + 2], as: UTF8.self), radix: 16) ?? 0
        }
        defer { scene.clearScene() }
        guard
            let rendered = try frontEnd.render(
                view, scene: scene, world: world, materials: registry, models: models, screenHeight: Self.screenHeight)
        else { return [] }
        lastView = rendered
        return ViewRows.rows(of: rendered, frontEnd: frontEnd, world: world, models: models)
    }

    /// Returns a point's light from the grid, or `none` without one (`R_LightForPoint`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The row.
    private func lightPoint(_ point: Vector3) -> [String] {
        guard let grid = world?.lightGrid else { return ["light", "none"] }
        let light = EntityLighting.sample(
            grid, at: point, ambientScale: settings.ambientScale, directedScale: settings.directedScale)
        return ViewRows.lightRow("light", light)
    }

    /// Returns an entity's light with the last view's lights (`R_SetupEntityLighting`).
    ///
    /// - Parameters:
    ///   - step: The step: origin and angles.
    ///   - registry: The registry, for the colour mappings.
    /// - Returns: The light's row and its ambient bytes' row.
    private func entityLight(_ step: ReferenceTrace.Step, registry: MaterialRegistry) -> [[String]] {
        let angles = Self.vector(step, at: 3)
        let hasWorld = (lastView?.view.flags ?? 0) & ViewFrontEnd.noWorldModel == 0
        let (light, bytes) = EntityLighting.light(
            at: Self.vector(step, at: 0), axis: Axis(Angles(pitch: angles.x, yaw: angles.y, roll: angles.z)),
            lights: lastView?.lights ?? [], grid: hasWorld ? world?.lightGrid : nil,
            mappings: registry.textures.mappings, scales: SIMD2(settings.ambientScale, settings.directedScale))
        let packed = UInt32(bytes.x) | UInt32(bytes.y) << 8 | UInt32(bytes.z) << 16 | UInt32(bytes.w) << 24
        return [ViewRows.lightRow("entitylight", light), ["ambientint", packed.eightHexadecimalDigits]]
    }
}
