// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
public import Quake3Foundation

/// Volumetric fog's froxel grid on the GPU: the textures, kernels and world inputs of `Shaders/FogVolume.metal`
/// (doc D-21).
///
/// The scene renderer makes one when a world with fog loads under `r_fog 2` (``FrameEncoder/fogVolume``) and loads
/// the world's fogs, light grid and sun into it (``load(fogs:grid:sun:)``); nothing is made per frame. Each frame
/// whose plan has a ``FramePlan/volume`` then records `froxelInject` into one of two injected grids, reading the
/// other as the last frame's, and `froxelIntegrate` into ``integrated``, which the frame's surfaces read. A frame
/// without a volume forgets the last view, so the next starts afresh. ``FroxelReference`` is the Swift reference.
///
/// ```swift
/// let volume = try FroxelVolume(renderer: renderer)
/// try volume.load(fogs: fogs, grid: world.lightGrid, sun: sun)
/// try volume.encodeFrame(plan, frame: buffers, shadows: shadowMaps, into: commandBuffer)
/// ```
public final class FroxelVolume {
    /// How much of the last frame's light each froxel keeps where the last frame saw it.
    public static let historyWeight: Float = 0.9

    /// The number of frames the light's sample point cycles through within each slice.
    public static let jitterCycle = 16

    /// The renderer whose queue the kernels run on.
    let renderer: MetalRenderer

    /// The two injected grids, `rgba16Float`: this frame's is written while the last frame's is read.
    public let injected: [any MTLTexture]

    /// The integrated grid, `rgba16Float`: after each slice, the light gathered in rgb and the opacity in w.
    public let integrated: any MTLTexture

    /// A depth texture bound in place of a missing sun map; never read.
    let placeholderMap: any MTLTexture

    /// A depth array bound in place of missing light maps; never read.
    let placeholderLayers: any MTLTexture

    /// The linear sampler, clamped to the edges, that surfaces read ``integrated`` with.
    let gridSampler: any MTLSamplerState

    /// The kernels: `froxelInject` and `froxelIntegrate`.
    let pipelines: (inject: any MTLComputePipelineState, integrate: any MTLComputePipelineState)

    /// The kernels' bindings.
    let arguments: any MTL4ArgumentTable

    /// The residency set of the grids and the world's buffers, added to the renderer's queue.
    let residency: any MTLResidencySet

    /// The world's fogs (``FroxelFog``), the haze last; at least one entry.
    private(set) var fogs: (any MTLBuffer)?

    /// The number of fogs in ``fogs``.
    public private(set) var fogCount = 0

    /// The world's light grid's points (``gridPoints(of:)``); at least one entry.
    private(set) var grid: (any MTLBuffer)?

    /// The light grid's placing in the uniforms: origin (w 1 with a grid), reciprocal cell size and point counts.
    private(set) var gridPlacing = (
        origin: SIMD4<Float>.zero, inverseCell: SIMD4<Float>.zero, size: SIMD4<UInt32>.zero
    )

    /// The world's sun, or `nil` without one.
    private(set) var sun: SunSetup?

    /// The last frame's view, or `nil` when the last frame had no volume.
    private(set) var lastView: FroxelView?

    /// The injected grid written next, 0 or 1.
    private(set) var currentGrid = 0

    /// The frames encoded since the world loaded, which picks the jitter.
    private(set) var framesEncoded = 0

    /// The uniforms of the last frame encoded, for tests.
    public private(set) var lastUniforms: FroxelUniforms?

    /// The lights the last frame encoded lit the fog with, those with shadow maps first; empty before a frame.
    public private(set) var lastLights: [FroxelLight] = []

    /// Makes the grids, the placeholders, the kernels and the bindings.
    ///
    /// - Parameter renderer: The renderer.
    /// - Throws: `EngineError.fatal` when Metal can't make something.
    public init(renderer: MetalRenderer) throws(EngineError) {
        self.renderer = renderer
        let device = renderer.device
        injected = try (0..<2).map { index throws(EngineError) in
            try Self.makeGrid(device, label: "Fog volume: injected \(index)")
        }
        integrated = try Self.makeGrid(device, label: "Fog volume: integrated")
        placeholderMap = try Self.makePlaceholder(device, type: .type2D, label: "Fog volume: no sun")
        placeholderLayers = try Self.makePlaceholder(device, type: .type2DArray, label: "Fog volume: no lights")
        gridSampler = try Self.makeGridSampler(device)
        pipelines = (
            try Self.makeKernel(renderer, name: "froxelInject"), try Self.makeKernel(renderer, name: "froxelIntegrate")
        )
        do {
            let table = MTL4ArgumentTableDescriptor()
            table.maxBufferBindCount = 5
            table.maxTextureBindCount = 5
            arguments = try device.makeArgumentTable(descriptor: table)
            residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        } catch {
            throw EngineError.fatal("Couldn't set up the fog volume: \(error)")
        }
        residency.addAllocations(injected + [integrated, placeholderMap, placeholderLayers])
        residency.commit()
        renderer.queue.addResidencySet(residency)
    }

    deinit {
        renderer.queue.removeResidencySet(residency)
    }

    /// Loads a world's fogs, light grid and sun, and forgets the last view.
    ///
    /// The scene renderer calls it at map load, while the back end is idle.
    ///
    /// - Parameters:
    ///   - fogs: The fogs: the world's boxes, then the haze when there is one.
    ///   - grid: The world's light grid, or `nil` without one.
    ///   - sun: The world's sun, or `nil` without one or without shadow maps.
    /// - Throws: `EngineError.fatal` when Metal can't make the buffers.
    public func load(fogs: [FroxelFog], grid: WorldLightGrid?, sun: SunSetup?) throws(EngineError) {
        let device = renderer.device
        let old = [self.fogs, self.grid].compactMap { $0 }
        if !old.isEmpty { residency.removeAllocations(old) }
        let blank = FroxelFog(
            FogVolume(bounds: Bounds(minimum: .zero, maximum: .zero), colour: .zero, distanceToOpaque: 1, glows: false))
        let points = Self.gridPoints(of: grid)
        guard let fogBuffer = ShadowMaps.makeBuffer(device, fogs.isEmpty ? [blank] : fogs),
            let gridBuffer = ShadowMaps.makeBuffer(device, points.isEmpty ? [SIMD4<Float>.zero] : points)
        else { throw EngineError.fatal("Couldn't make the fog volume's world buffers") }
        self.fogs = fogBuffer
        self.grid = gridBuffer
        residency.addAllocations([fogBuffer, gridBuffer])
        residency.commit()
        fogCount = fogs.count
        if let grid, !points.isEmpty {
            gridPlacing = (
                SIMD4(grid.origin, 1), SIMD4(grid.inverseCellSize, 0),
                SIMD4(SIMD3<UInt32>(truncatingIfNeeded: grid.size), 0)
            )
        } else {
            gridPlacing = (.zero, .zero, .zero)
        }
        self.sun = sun
        lastView = nil
        framesEncoded = 0
        lastUniforms = nil
        lastLights = []
    }

    /// Forgets the last frame's view, so the next frame keeps nothing from it.
    func forgetView() {
        lastView = nil
    }

    /// Ends a frame's encoding: keeps its view, lights and uniforms, and swaps the injected grids.
    ///
    /// - Parameters:
    ///   - frame: The frame's view and lights.
    ///   - uniforms: The uniforms it was encoded with.
    func finishFrame(_ frame: FroxelFrame, uniforms: FroxelUniforms) {
        lastView = frame.view
        lastLights = Array(frame.lights.prefix(FroxelLighting.lightCapacity))
        lastUniforms = uniforms
        currentGrid = 1 - currentGrid
        framesEncoded += 1
    }

    /// Returns the light grid's points as the kernel reads them: ambient plus directed light over 255 in rgb, and
    /// in w 1 where there is ambient light, 0 inside walls.
    ///
    /// - Parameter grid: The grid, or `nil`.
    /// - Returns: One value a point, along x, then y, then z; empty without a grid.
    public static func gridPoints(of grid: WorldLightGrid?) -> [SIMD4<Float>] {
        guard let grid else { return [] }
        let count = grid.size.x * grid.size.y * grid.size.z
        return (0..<count).map { index in
            let base = index * 8
            let ambient = SIMD3<Float>(
                Float(grid.byte(at: base)), Float(grid.byte(at: base + 1)), Float(grid.byte(at: base + 2)))
            let directed = SIMD3<Float>(
                Float(grid.byte(at: base + 3)), Float(grid.byte(at: base + 4)), Float(grid.byte(at: base + 5)))
            return SIMD4((ambient + directed) / 255, ambient == .zero ? 0 : 1)
        }
    }

    /// Returns the sample point's place within its slice for a frame: the base-2 Halton sequence, cycling every
    /// ``jitterCycle`` frames.
    ///
    /// ```swift
    /// FroxelVolume.jitter(frame: 0)  // 0.5
    /// FroxelVolume.jitter(frame: 1)  // 0.25
    /// ```
    ///
    /// - Parameter frame: The frame's number since the world loaded.
    /// - Returns: The place, above 0 and below 1.
    public static func jitter(frame: Int) -> Float {
        var index = frame % jitterCycle + 1
        var fraction: Float = 0.5
        var value: Float = 0
        while index > 0 {
            value += Float(index % 2) * fraction
            index /= 2
            fraction /= 2
        }
        return value
    }
}
