// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation

extension WorldLoader {
    /// Makes every surface, then stitches the patches and shares their errors (`R_LoadSurfaces`).
    ///
    /// After the errors are shared every patch's height errors are zero: id's `R_MovePatchSurfacesToHunk` copies
    /// them onto themselves instead of into the hunk copy, which the hunk had zeroed, so only the first row
    /// of each patch ever drops out at a distance.
    ///
    /// - Parameter materials: The registry, which finds each surface's material.
    /// - Returns: The surfaces, in the map's order.
    /// - Throws: `EngineError.drop` when a triangle surface has a bad index or an image is damaged.
    mutating func loadSurfaces(using materials: inout MaterialRegistry) throws(EngineError) -> [WorldSurface] {
        var surfaces: [WorldSurface] = []
        surfaces.reserveCapacity(map.surfaces.count)
        var grids = [PatchGrid?](repeating: nil, count: map.surfaces.count)
        var counts = (faces: 0, meshes: 0, triangles: 0, flares: 0)
        for (index, surface) in map.surfaces.enumerated() {
            let fogIndex = surface.fogNumber + 1
            switch surface.kind {
            case .patch(let width, let height):
                let material = try material(for: surface, lightmap: Self.selection(surface.lighting), in: &materials)
                counts.meshes += 1
                if map.materials[surface.materialIndex].surfaceFlags.contains(.noDraw) {
                    surfaces.append(WorldSurface(material: material, fogIndex: fogIndex, shape: .skipped))
                    continue
                }
                let points = surface.vertices.map { drawVertex(map.vertices[$0], normal: map.vertices[$0].normal) }
                var grid = PatchGrid(
                    subdividing: points, width: width, height: height, subdivisions: settings.subdivisions)
                let low = surface.lightmapVectors[0]
                let origin = (low + surface.lightmapVectors[1]) * 0.5
                grid.lodOrigin = origin
                grid.lodRadius = (low - origin).length
                grids[index] = grid
                surfaces.append(WorldSurface(material: material, fogIndex: fogIndex, shape: .grid(grid)))
            case .triangleSoup:
                let material = try material(for: surface, lightmap: .byVertex, in: &materials)
                counts.triangles += 1
                let vertices = surface.vertices.map { drawVertex(map.vertices[$0], normal: map.vertices[$0].normal) }
                let indexes = Array(map.indexes[surface.indexes])
                guard indexes.allSatisfy({ (0..<Int32(vertices.count)).contains($0) }) else {
                    throw EngineError.drop("Bad index in triangle surface")
                }
                let triangles = WorldTriangles(
                    bounds: Bounds(containing: vertices.map(\.position)), vertices: vertices, indexes: indexes)
                surfaces.append(WorldSurface(material: material, fogIndex: fogIndex, shape: .triangles(triangles)))
            case .planar:
                surfaces.append(try face(surface, fogIndex: fogIndex, materials: &materials))
                counts.faces += 1
            case .flare:
                let material = try material(for: surface, lightmap: .byVertex, in: &materials)
                counts.flares += 1
                let flare = WorldFlare(
                    origin: surface.lightmapOrigin, colour: surface.lightmapVectors[0],
                    normal: surface.lightmapVectors[2])
                surfaces.append(WorldSurface(material: material, fogIndex: fogIndex, shape: .flare(flare)))
            }
        }
        let stitches = WorldStitching.stitchAll(&grids)
        notices.append(ConsoleNotice("stitched \(stitches) LoD cracks\n"))
        WorldStitching.shareErrors(&grids)
        for (index, grid) in grids.enumerated() {
            guard var grid else { continue }
            grid.heightLodError = [Float](repeating: 0, count: grid.height)
            let old = surfaces[index]
            surfaces[index] = WorldSurface(material: old.material, fogIndex: old.fogIndex, shape: .grid(grid))
        }
        notices.append(
            ConsoleNotice(
                "...loaded \(counts.faces) faces, \(counts.meshes) meshes, \(counts.triangles) trisurfs, "
                    + "\(counts.flares) flares\n"))
        return surfaces
    }

    /// Returns the material selection for a surface's lighting in the file.
    ///
    /// - Parameter lighting: The surface's lighting.
    /// - Returns: The matching `LIGHTMAP_*` selection.
    static func selection(_ lighting: MaterialLighting) -> LightmapSelection {
        switch lighting {
        case .lightmap(let index): .index(index)
        case .dynamic: .none
        case .white: .whiteImage
        case .vertex: .byVertex
        case .flat: .twoDimensional
        }
    }

    /// Returns a surface's material (`ShaderForShaderNum`, then `r_singleShader`).
    ///
    /// Lit by vertices every surface asks for ``LightmapSelection/byVertex``; full bright, for
    /// ``LightmapSelection/whiteImage``. A material with errors becomes the default one.
    ///
    /// - Parameters:
    ///   - surface: The surface.
    ///   - lightmap: The light the surface asks for.
    ///   - materials: The registry.
    /// - Returns: The material's handle.
    /// - Throws: `EngineError.drop` when an image is damaged.
    func material(
        for surface: MapSurface, lightmap: LightmapSelection, in materials: inout MaterialRegistry
    ) throws(EngineError) -> MaterialHandle {
        var lightmap = lightmap
        if settings.usesVertexLighting { lightmap = .byVertex }
        if settings.isFullbright { lightmap = .whiteImage }
        let handle = try materials.find(
            map.materials[surface.materialIndex].name, lightmap: lightmap, mipmapsRawImage: true)
        if materials[handle].isDefault { return materials.defaultMaterial }
        if settings.usesSingleMaterial && materials[handle].sky == nil { return materials.defaultMaterial }
        return handle
    }

    /// Returns a vertex of the map as the renderer keeps it, its colour shifted for overbright.
    ///
    /// - Parameters:
    ///   - vertex: The map's vertex.
    ///   - normal: The normal to give it.
    /// - Returns: The vertex.
    func drawVertex(_ vertex: MapVertex, normal: Vector3) -> DrawVertex {
        DrawVertex(
            position: vertex.position, texture: vertex.textureCoordinates, lightmap: vertex.lightmapCoordinates,
            normal: normal, colour: shifted(vertex.colour))
    }

    /// Makes a flat face (`ParseFace`).
    ///
    /// A face with more than 64 points keeps the first 64 and the default material, with id's warning; its
    /// triangles that name a dropped point are dropped too, where id would read past its points.
    ///
    /// - Parameters:
    ///   - surface: The map's surface.
    ///   - fogIndex: The fog's index, counting from 1.
    ///   - materials: The registry.
    /// - Returns: The surface.
    /// - Throws: `EngineError.drop` when an image is damaged.
    private mutating func face(
        _ surface: MapSurface, fogIndex: Int, materials: inout MaterialRegistry
    ) throws(EngineError) -> WorldSurface {
        var material = try material(for: surface, lightmap: Self.selection(surface.lighting), in: &materials)
        var pointRange = surface.vertices
        if pointRange.count > Self.maximumFacePoints {
            notices.append(ConsoleNotice("WARNING: MAX_FACE_POINTS exceeded: \(pointRange.count)\n"))
            pointRange = pointRange.lowerBound..<(pointRange.lowerBound + Self.maximumFacePoints)
            material = materials.defaultMaterial
        }
        let normal = surface.lightmapVectors[2]
        let vertices = pointRange.map { drawVertex(map.vertices[$0], normal: normal) }
        var indexes = Array(map.indexes[surface.indexes])
        if surface.vertices.count > Self.maximumFacePoints {
            indexes = stride(from: 0, to: indexes.count - indexes.count % 3, by: 3).flatMap { start in
                let triangle = indexes[start..<(start + 3)]
                return triangle.allSatisfy { $0 >= 0 && $0 < Int32(Self.maximumFacePoints) } ? Array(triangle) : []
            }
        }
        let distance = vertices.first.map { $0.position.dot(normal) } ?? 0
        let face = WorldFace(plane: Plane(normal: normal, distance: distance), vertices: vertices, indexes: indexes)
        return WorldSurface(material: material, fogIndex: fogIndex, shape: .face(face))
    }
}
