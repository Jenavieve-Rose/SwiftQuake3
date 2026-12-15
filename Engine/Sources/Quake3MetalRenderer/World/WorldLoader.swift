// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation

/// The steps of loading a world, each a function of `tr_bsp.c`.
///
/// ``RenderWorld/init(map:name:materials:settings:)`` makes one and calls its steps in id's order. The loader
/// collects the messages id prints.
struct WorldLoader {
    /// The most points a flat face keeps (`MAX_FACE_POINTS`, `tr_local.h`).
    static let maximumFacePoints = 64

    /// The parsed map.
    let map: BSPFile

    /// The cvars.
    let settings: WorldSettings

    /// The overbright bits the display shows (`tr.overbrightBits`).
    let overbrightBits: Int

    /// The messages printed so far.
    var notices: [ConsoleNotice] = []

    /// Creates a loader for a map.
    ///
    /// - Parameters:
    ///   - map: The parsed map.
    ///   - settings: The cvars.
    ///   - overbrightBits: The overbright bits the display shows.
    init(map: BSPFile, settings: WorldSettings, overbrightBits: Int) {
        self.map = map
        self.settings = settings
        self.overbrightBits = overbrightBits
    }

    /// Returns a colour shifted from the map's overbright range into the display's (`R_ColorShiftLightingBytes`).
    ///
    /// A colour that would pass 255 is scaled down by its largest component instead of saturating to white; the
    /// fourth byte is kept.
    ///
    /// - Parameter colour: Red, green, blue and alpha.
    /// - Returns: The shifted colour.
    func shifted(_ colour: SIMD4<UInt8>) -> SIMD4<UInt8> {
        let shift = settings.mapOverbrightBits - overbrightBits
        var rgb = SIMD3<Int>(Int(colour.x), Int(colour.y), Int(colour.z))
        // A negative shift is undefined in C; x86 shifts by the count modulo 32, which no retail setting gives.
        rgb = shift >= 0 ? rgb &<< SIMD3(repeating: shift) : rgb &>> SIMD3(repeating: -shift)
        if (rgb.x | rgb.y | rgb.z) > 255 {
            let largest = rgb.max()
            rgb = rgb &* 255 / largest
        }
        return SIMD4(
            UInt8(truncatingIfNeeded: rgb.x), UInt8(truncatingIfNeeded: rgb.y), UInt8(truncatingIfNeeded: rgb.z),
            colour.w)
    }

    // MARK: Lightmaps

    /// Turns the map's lightmaps into textures and gives them to the materials (`R_LoadLightmaps`).
    ///
    /// Lit by vertices, the map has no lightmap textures. `r_lightmap 2` colours each texel by its brightness.
    /// Each lightmap is a texture of the registry, as in id; ``TextureCache`` packs them into atlas pages when
    /// they are sent to the GPU (``LightmapAtlas``).
    ///
    /// - Parameter materials: The registry, whose texture registry gains `*lightmap0` onwards.
    /// - Returns: The textures and their texels.
    /// - Throws: `EngineError.drop` as ``TextureRegistry/create(_:image:isMipmapped:allowsPicmip:wrap:)``.
    mutating func loadLightmaps(
        into materials: inout MaterialRegistry
    ) throws(EngineError) -> ([TextureHandle], [ImageData]) {
        guard !map.lightmaps.isEmpty, !settings.usesVertexLighting else { return ([], []) }
        var handles: [TextureHandle] = []
        var images: [ImageData] = []
        var brightest: Float = 0
        let side = Lightmap.side
        for (index, lightmap) in map.lightmaps.enumerated() {
            var texels = [UInt8](repeating: 255, count: side * side * 4)
            for texel in 0..<(side * side) {
                let source = lightmap.pixels[(texel * 3)..<(texel * 3 + 3)]
                let rgb: SIMD3<UInt8>
                if settings.lightmapMode == 2 {
                    (rgb, brightest) = Self.intensityColour(source, brightest: brightest)
                } else {
                    let colour = shifted(
                        SIMD4(
                            source[source.startIndex], source[source.startIndex + 1],
                            source[source.startIndex + 2], 255))
                    rgb = SIMD3(colour.x, colour.y, colour.z)
                }
                texels[texel * 4] = rgb.x
                texels[texel * 4 + 1] = rgb.y
                texels[texel * 4 + 2] = rgb.z
            }
            let image = ImageData(width: side, height: side, pixels: texels)
            handles.append(
                try materials.textures.create(
                    "*lightmap\(index)", image: image, isMipmapped: false, allowsPicmip: false, wrap: .clamp))
            images.append(image)
        }
        if settings.lightmapMode == 2 {
            notices.append(ConsoleNotice("Brightest lightmap value: \(CConversion.truncated(brightest * 255))\n"))
        }
        materials.useLightmaps(handles)
        return (handles, images)
    }

    /// Returns the debugging colour of a lightmap texel, and the brightest intensity so far (`r_lightmap 2`).
    ///
    /// - Parameters:
    ///   - source: The texel's red, green and blue.
    ///   - brightest: The brightest intensity before this texel.
    /// - Returns: The colour from id's `HSVtoRGB`, and the new brightest intensity.
    private static func intensityColour(
        _ source: ArraySlice<UInt8>, brightest: Float
    ) -> (SIMD3<UInt8>, Float) {
        let start = source.startIndex
        var intensity =
            0.33 * Float(source[start]) + 0.685 * Float(source[start + 1])
            + 0.063 * Float(source[start + 2])
        intensity = intensity > 255 ? 1 : intensity / 255
        // HSVtoRGB( intensity, 1.00, 0.50 ): p is 0, so only q, t and v remain.
        let hue = intensity * 5
        let sector = Int(hue.rounded(.down))
        let fraction = hue - Float(sector)
        let (value, q, t): (Float, Float, Float) = (0.5, 0.5 * (1 - fraction), 0.5 * fraction)
        let rgb: SIMD3<Float> =
            switch sector {
            case 0: SIMD3(value, t, 0)
            case 1: SIMD3(q, value, 0)
            case 2: SIMD3(0, value, t)
            case 3: SIMD3(0, q, value)
            case 4: SIMD3(t, 0, value)
            case 5: SIMD3(value, 0, q)
            default: .zero  // id's switch leaves the array as it was: zeros on its stack in practice.
            }
        return (
            SIMD3(CConversion.byte(rgb.x * 255), CConversion.byte(rgb.y * 255), CConversion.byte(rgb.z * 255)),
            max(brightest, intensity)
        )
    }

    // MARK: Fogs

    /// Makes the fog volumes, with an empty one first (`R_LoadFogs`).
    ///
    /// - Parameter materials: The registry, which finds each fog's material.
    /// - Returns: The volumes.
    /// - Throws: `EngineError.drop` when a fog's brush, or its six axial sides, are out of range.
    mutating func loadFogs(using materials: inout MaterialRegistry) throws(EngineError) -> [WorldFog] {
        var fogs = [
            WorldFog(
                brushIndex: 0, bounds: Bounds(minimum: .zero, maximum: .zero), parameters: nil, colour: .zero,
                distanceScale: 0, surface: nil)
        ]
        for fog in map.fogs {
            guard map.brushes.indices.contains(fog.brushIndex) else {
                throw EngineError.drop("fog brushNumber out of range")
            }
            let firstSide = map.brushes[fog.brushIndex].sides.lowerBound
            guard firstSide <= map.brushSides.count - 6 else {
                throw EngineError.drop("fog brush sideNumber out of range")
            }
            func distance(_ side: Int) -> Float { map.planes[map.brushSides[firstSide + side].planeIndex].distance }
            let bounds = Bounds(
                minimum: Vector3(-distance(0), -distance(2), -distance(4)),
                maximum: Vector3(distance(1), distance(3), distance(5)))
            let handle = try materials.find(fog.materialName, lightmap: .none, mipmapsRawImage: true)
            let parameters = materials[handle].fog
            let colour = (parameters?.colour ?? .zero) * materials.textures.mappings.identityLight
            let depth = parameters?.depthForOpaque ?? 0
            var surface: SIMD4<Float>?
            if let side = fog.visibleSide {
                let plane = map.planes[map.brushSides[firstSide + side].planeIndex]
                surface = SIMD4(Vector3.zero - plane.normal, -plane.distance)
            }
            fogs.append(
                WorldFog(
                    brushIndex: fog.brushIndex, bounds: bounds, parameters: parameters,
                    colour: SIMD4(
                        CConversion.byte(colour.x * 255), CConversion.byte(colour.y * 255),
                        CConversion.byte(colour.z * 255), 255),
                    distanceScale: 1 / ((depth < 1 ? 1 : depth) * 8), surface: surface))
        }
        return fogs
    }

    // MARK: Tree

    /// Makes the tree's nodes then leaves, and links each to its parent (`R_LoadNodesAndLeafs`, `R_SetParent`).
    ///
    /// - Returns: The nodes and the number of decision nodes.
    func loadTree() -> ([WorldNode], Int) {
        let decisionCount = map.nodes.count
        func index(of child: MapNode.Child) -> Int {
            switch child {
            case .node(let index): index
            case .leaf(let index): decisionCount + index
            }
        }
        var nodes = map.nodes.map {
            WorldNode(
                bounds: $0.bounds, planeIndex: $0.planeIndex, children: SIMD2(index(of: $0.front), index(of: $0.back)),
                cluster: 0, area: 0, markSurfaces: 0..<0, parent: nil)
        }
        nodes += map.leafs.map {
            WorldNode(
                bounds: $0.bounds, planeIndex: nil, children: .zero, cluster: $0.cluster, area: $0.area,
                markSurfaces: $0.surfaceStart..<($0.surfaceStart + $0.surfaces.count), parent: nil)
        }
        guard !nodes.isEmpty else { return (nodes, decisionCount) }
        // R_SetParent walks down from the root; a child reached twice keeps its last parent.
        var stack = [(0, Int?.none)]
        while let (node, parent) = stack.popLast() {
            nodes[node].parent = parent
            guard !nodes[node].isLeaf else { continue }
            stack.append((nodes[node].children[1], node))
            stack.append((nodes[node].children[0], node))
        }
        return (nodes, decisionCount)
    }

    // MARK: Entities and the light grid

    /// Applies the world entity's `remapshader` and, lit by vertices, `vertexremapshader` keys (`R_LoadEntities`).
    ///
    /// A value without a semicolon stops the world's keys being read, as id's `break` does.
    ///
    /// - Parameter materials: The registry whose materials are remapped.
    /// - Throws: `EngineError.drop` when a material's image is damaged.
    mutating func applyRemaps(to materials: inout MaterialRegistry) throws(EngineError) {
        for pair in map.entities.first?.pairs ?? [] {
            let key = pair.key.gameBytes
            let isVertex = key.starts(with: "vertexremapshader".gameBytes)
            guard isVertex || key.starts(with: "remapshader".gameBytes) else { continue }
            let value = pair.value.gameBytes
            guard let semicolon = value.firstIndex(of: UInt8(ascii: ";")) else {
                let kind = isVertex ? "vertexshaderremap" : "shaderremap"
                notices.append(ConsoleNotice("WARNING: no semi colon in \(kind) '\(pair.value)'\n"))
                break
            }
            guard !isVertex || settings.usesVertexLighting else { continue }
            let old = String(gameBytes: Array(value[..<semicolon]))
            let new = String(gameBytes: Array(value[(semicolon + 1)...]))
            try materials.remap(old, to: new, timeOffset: "0")
        }
    }

    /// Returns the light grid with its colours shifted for overbright (`R_LoadLightGrid`).
    ///
    /// - Returns: The grid, or `nil` when the map's lump doesn't fit its world.
    mutating func loadLightGrid() -> WorldLightGrid? {
        guard let grid = map.lightGrid else {
            notices.append(ConsoleNotice("WARNING: light grid mismatch\n"))
            return nil
        }
        var samples = grid.samples
        for point in stride(from: 0, to: samples.count, by: LightGrid.sampleSize) {
            for start in [point, point + 3] {
                let colour = shifted(SIMD4(samples[start], samples[start + 1], samples[start + 2], 0))
                samples[start] = colour.x
                samples[start + 1] = colour.y
                samples[start + 2] = colour.z
            }
        }
        return WorldLightGrid(
            origin: grid.origin, cellSize: grid.cellSize, inverseCellSize: 1 / grid.cellSize, size: grid.size,
            samples: samples)
    }
}
