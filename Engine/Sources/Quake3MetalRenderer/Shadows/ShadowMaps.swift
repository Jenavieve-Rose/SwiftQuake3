// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
public import Quake3Foundation

/// The shadow maps of volumetric fog and what draws them: the sun's two maps and the dynamic lights' faces
/// (doc D-21).
///
/// Every map holds depth, 0 nearest the light. The sun's static map (``worldMap``, ``SunSetup/worldResolution``
/// texels a side) covers the whole world along the sun's parallel light (``SunProjection``) and is drawn once when a
/// map loads, by ``load(_:sun:)``, which waits for the GPU. The sun's map of moving things (``movingMap``,
/// ``SunSetup/movingResolution`` texels a side) covers a square around the viewer and is drawn each frame. The
/// lights' maps (``lightMaps``) are one array of ``lightResolution``-texel layers, six for each light a frame
/// shadows (``LightProjection``), all drawn each frame in one pass. The frame's maps are drawn by
/// ``encodeFrame(_:frame:into:)``, after the stage maths. A point is in shadow when a map holds a depth nearer its
/// light than the point's.
///
/// The scene renderer makes one when a world loads under `r_fog 2` (``FrameEncoder/fogShadows``), sized for the
/// world's sun and `r_fogShadowLights`, and keeps it for later worlds that need the same maps, so its textures,
/// pipelines and states are never made during a frame. The world's casters stay on the GPU (``worldPoints``)
/// because the lights draw the ones near them each frame.
///
/// ```swift
/// let shadows = try ShadowMaps(renderer: renderer, hasSun: true, lightCount: 4)
/// try shadows.load(ShadowCasters(world: world, registry: materials), sun: projection)
/// ```
public final class ShadowMaps {
    /// The most lights a frame can shadow: the highest value of `r_fogShadowLights`.
    public static let maximumLights = 8

    /// The texels a side of each face of a light's maps.
    public static let lightResolution = 512

    /// The most views a frame's shadows use: the sun's map of moving things and six for each light.
    static let viewCapacity = 1 + 6 * maximumLights

    /// The depth format of every map.
    static let depthFormat = MTLPixelFormat.depth32Float

    /// The renderer whose device and queue the maps use.
    let renderer: MetalRenderer

    /// The sun's static map of the world, or `nil` when the maps were made for a world without a sun.
    public let worldMap: (any MTLTexture)?

    /// The sun's map of moving things around the viewer, or `nil` without a sun.
    public let movingMap: (any MTLTexture)?

    /// The lights' faces, six layers for each light, or `nil` when no light is shadowed.
    public let lightMaps: (any MTLTexture)?

    /// The most lights a frame can shadow with these maps.
    public let lightCount: Int

    /// The corners of the loaded world's casters (``ShadowCasters/points``), or `nil` before a world loads.
    private(set) var worldPoints: (any MTLBuffer)?

    /// The depth-only pipelines: the sun's world and moving things, and the lights' world and moving things.
    let pipelines:
        (
            sunWorld: any MTLRenderPipelineState, sunCaster: any MTLRenderPipelineState,
            lightWorld: any MTLRenderPipelineState, lightCaster: any MTLRenderPipelineState
        )

    /// Depth tested nearer and written.
    let depthState: any MTLDepthStencilState

    /// The table that binds the points or vertices, the model's matrix and the views.
    let arguments: any MTL4ArgumentTable

    /// The allocator of ``commandBuffer``.
    private let allocator: any MTL4CommandAllocator

    /// The command buffer the static map is drawn with.
    private let commandBuffer: any MTL4CommandBuffer

    /// The event the queue signals when a static map is finished.
    private let finished: any MTLSharedEvent

    /// The number of static maps sent, which is the value ``finished`` reaches when the last is done.
    private var submissions: UInt64 = 0

    /// The maps and the world's buffers, kept resident on the renderer's queue.
    private let residency: any MTLResidencySet

    /// Creates the maps, the pipelines and the states.
    ///
    /// - Parameters:
    ///   - renderer: The renderer.
    ///   - hasSun: Whether to make the sun's two maps.
    ///   - lightCount: The most lights a frame shadows, 0 to ``maximumLights``.
    /// - Throws: `EngineError.fatal` when Metal can't make one of them.
    public init(renderer: MetalRenderer, hasSun: Bool, lightCount: Int) throws(EngineError) {
        self.renderer = renderer
        let device = renderer.device
        self.lightCount = min(max(lightCount, 0), Self.maximumLights)
        worldMap = hasSun ? try Self.makeMap(device, size: SunSetup.worldResolution, label: "Sun shadow: world") : nil
        movingMap =
            hasSun ? try Self.makeMap(device, size: SunSetup.movingResolution, label: "Sun shadow: moving") : nil
        lightMaps =
            self.lightCount > 0
            ? try Self.makeMap(device, size: Self.lightResolution, layers: 6 * self.lightCount, label: "Light shadows")
            : nil
        pipelines = (
            try Self.makePipeline(renderer, vertex: "sunWorldVertex"),
            try Self.makePipeline(renderer, vertex: "sunCasterVertex"),
            try Self.makePipeline(renderer, vertex: "lightWorldVertex", isLayered: true),
            try Self.makePipeline(renderer, vertex: "lightCasterVertex", isLayered: true)
        )
        let depth = MTLDepthStencilDescriptor()
        depth.label = "Fog shadow"
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth),
            let commandBuffer = device.makeCommandBuffer(), let finished = device.makeSharedEvent()
        else { throw EngineError.fatal("Couldn't make the fog's shadow states") }
        self.depthState = depthState
        self.commandBuffer = commandBuffer
        self.finished = finished
        do {
            let table = MTL4ArgumentTableDescriptor()
            table.maxBufferBindCount = 3
            arguments = try device.makeArgumentTable(descriptor: table)
            allocator = try device.makeCommandAllocator(descriptor: MTL4CommandAllocatorDescriptor())
            residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        } catch {
            throw EngineError.fatal("Couldn't set up the fog's shadows: \(error)")
        }
        residency.addAllocations([worldMap, movingMap, lightMaps].compactMap { $0 })
        residency.commit()
        renderer.queue.addResidencySet(residency)
    }

    deinit {
        _ = finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout)
        renderer.queue.removeResidencySet(residency)
    }

    /// Returns `true` if the maps are the ones a world needs; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - hasSun: Whether the world has a sun.
    ///   - lightCount: The most lights a frame shadows.
    /// - Returns: Whether these maps fit.
    func fits(hasSun: Bool, lightCount: Int) -> Bool {
        (worldMap != nil) == hasSun && self.lightCount == min(max(lightCount, 0), Self.maximumLights)
    }

    /// Takes a newly loaded world's casters: keeps their points for the lights and draws the sun's static map.
    ///
    /// The scene renderer calls it when a world loads, after its materials have reached the GPU and while the
    /// back end is idle, and waits for the GPU here. A world with no casters leaves the static map clear: everything
    /// is lit.
    ///
    /// - Parameters:
    ///   - casters: The world's casters.
    ///   - sun: The static map's projection, ``SunProjection/world(direction:bounds:)``, or `nil` without a sun.
    /// - Throws: `EngineError.fatal` when Metal can't make the buffers or the GPU doesn't finish.
    public func load(_ casters: ShadowCasters, sun: SunProjection?) throws(EngineError) {
        let device = renderer.device
        if let old = worldPoints { residency.removeAllocation(old) }
        worldPoints = Self.makeBuffer(device, casters.points.isEmpty ? [SIMD4<Float>.zero] : casters.points)
        guard let points = worldPoints else { throw EngineError.fatal("Couldn't make the world's shadow casters") }
        residency.addAllocation(points)
        residency.commit()
        guard let worldMap, let sun else { return }
        let uniforms = [MaterialUniforms(clipFromWorld: sun.clipFromWorld, clipPlane: SIMD4(0, 0, 0, 1))]
        guard let indices = Self.makeBuffer(device, casters.indices.isEmpty ? [UInt32(0)] : casters.indices),
            let projection = Self.makeBuffer(device, uniforms)
        else { throw EngineError.fatal("Couldn't make the buffers of the sun's world shadow") }
        let buffers: [any MTLAllocation] = [indices, projection]
        residency.addAllocations(buffers)
        residency.commit()
        defer {
            residency.removeAllocations(buffers)
            residency.commit()
        }
        allocator.reset()
        commandBuffer.beginCommandBuffer(allocator: allocator)
        submissions += 1
        let encoder = try beginPass(on: worldMap, into: commandBuffer, label: "Sun shadow: world")
        if !casters.indices.isEmpty {
            encoder.setRenderPipelineState(pipelines.sunWorld)
            arguments.setAddress(points.gpuAddress, index: 0)
            arguments.setAddress(projection.gpuAddress, index: 1)
            encoder.setArgumentTable(arguments, stages: .vertex)
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: casters.indices.count, indexType: .uint32,
                indexBuffer: indices.gpuAddress, indexBufferLength: indices.length)
        }
        encoder.endEncoding()
        commandBuffer.endCommandBuffer()
        renderer.queue.commit([commandBuffer])
        renderer.queue.signalEvent(finished, value: submissions)
        guard finished.wait(untilSignaledValue: submissions, timeoutMS: MetalRenderer.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish the sun's world shadow")
        }
    }

    /// Begins a pass that clears a map, or every layer of an array, to the far depth and keeps what it draws.
    ///
    /// - Parameters:
    ///   - map: The map.
    ///   - commandBuffer: The command buffer.
    ///   - label: The pass's name in captures.
    /// - Returns: The encoder, with the depth state, viewport and culling set; the sun's maps also clamp depth.
    /// - Throws: `EngineError.fatal` when Metal can't begin it.
    func beginPass(
        on map: any MTLTexture, into commandBuffer: any MTL4CommandBuffer, label: String
    ) throws(EngineError) -> any MTL4RenderCommandEncoder {
        let pass = MTL4RenderPassDescriptor()
        pass.depthAttachment.texture = map
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 1
        if map.textureType == .type2DArray { pass.renderTargetArrayLength = map.arrayLength }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the pass \(label)")
        }
        encoder.label = label
        encoder.setDepthStencilState(depthState)
        // Both sides cast. Along the sun, anything above the map's nearest height still casts, at depth 0.
        encoder.setCullMode(.none)
        if map.textureType != .type2DArray { encoder.setDepthClipMode(.clamp) }
        encoder.setViewport(
            MTLViewport(
                originX: 0, originY: 0, width: Double(map.width), height: Double(map.height), znear: 0, zfar: 1))
        return encoder
    }
}
