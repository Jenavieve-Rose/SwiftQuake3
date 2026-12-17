// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
import Quake3Assets
public import Quake3Foundation

/// The render pipelines and depth-stencil states that material stages are drawn with.
///
/// The renderer makes one at setup, with the six depth-stencil states every stage can need (depth written or not,
/// tested less-or-equal, equal or not at all). Pipelines are compiled through the renderer's `MTL4Compiler` by
/// ``prepare(_:)`` when ``MaterialRegistry`` reports new keys, which happens when materials are registered or a
/// map is loaded, so that drawing only looks them up.
///
/// ```swift
/// let pipelines = try MaterialPipelines(renderer: renderer)
/// try pipelines.prepare(registry.takePendingPipelineKeys())
/// let state = pipelines[key]
/// ```
public final class MaterialPipelines {
    /// The pixel format of the target materials draw into.
    public static let colourFormat = RenderTargets.framePixelFormat

    /// The renderer whose library and compiler make the pipelines.
    private let renderer: MetalRenderer

    /// The pipelines by key.
    private var pipelines: [PipelineKey: any MTLRenderPipelineState] = [:]

    /// The samples a pixel has in the targets ``pipelines`` were compiled for.
    private var sampleCount = 1

    /// A Boolean value that indicates whether ``prepare(_:)`` also compiles each key's per-pixel fog variant and
    /// the per-pixel fog pass (``FogMode/isPerPixel``); off for id's fog, which needs none of them.
    public private(set) var compilesPixelFog = false

    /// A Boolean value that indicates whether every key that a fog fades gets a variant reading volumetric fog's
    /// froxel volume (``PipelineKey/volumeVariant``), with ``PipelineKey/volumeFogPass``: under `r_fog 2`.
    public private(set) var compilesVolumeFog = false

    /// The depth-stencil states, by ``depthStateIndex(writesDepth:test:)``.
    private let depthStates: [any MTLDepthStencilState]

    /// The depth-stencil states of volume shadows' passes, by their use of the stencil.
    private let stencilStates: [StencilUse: any MTLDepthStencilState]

    /// Makes the depth-stencil states; no pipeline yet.
    ///
    /// - Parameter renderer: The renderer to draw with.
    /// - Throws: `EngineError.fatal` when the device can't make a state.
    public init(renderer: MetalRenderer) throws(EngineError) {
        self.renderer = renderer
        var states: [any MTLDepthStencilState] = []
        for writesDepth in [false, true] {
            for test in [DepthTest.lessOrEqual, .equal, .disabled] {
                let descriptor = Self.depthDescriptor(writesDepth: writesDepth, test: test)
                guard let state = renderer.device.makeDepthStencilState(descriptor: descriptor) else {
                    throw EngineError.fatal("Couldn't make the depth state \(descriptor.label ?? "")")
                }
                states.append(state)
            }
        }
        depthStates = states
        var stencils: [StencilUse: any MTLDepthStencilState] = [:]
        for use in [StencilUse.increment, .decrement, .shadowed, .incrementHidden, .decrementHidden] {
            let descriptor = Self.stencilDescriptor(use)
            guard let state = renderer.device.makeDepthStencilState(descriptor: descriptor) else {
                throw EngineError.fatal("Couldn't make the depth state \(descriptor.label ?? "")")
            }
            stencils[use] = state
        }
        stencilStates = stencils
    }

    /// The number of pipelines compiled.
    public var count: Int { pipelines.count }

    /// Accesses the pipeline for a key, or `nil` when ``prepare(_:)`` hasn't compiled it.
    ///
    /// - Parameter key: The stage's key.
    public subscript(key: PipelineKey) -> (any MTLRenderPipelineState)? { pipelines[key] }

    /// Returns the depth-stencil state for a stage.
    ///
    /// - Parameters:
    ///   - writesDepth: `true` when the stage writes depth.
    ///   - test: How the stage tests depth.
    /// - Returns: The state, made at setup.
    public func depthState(writesDepth: Bool, test: DepthTest) -> any MTLDepthStencilState {
        depthStates[Self.depthStateIndex(writesDepth: writesDepth, test: test)]
    }

    /// Returns the depth-stencil state for a pass that may use the stencil.
    ///
    /// A pass that leaves the stencil alone gets ``depthState(writesDepth:test:)``'s; a volume shadow's pass
    /// gets its own, whose depth settings are fixed as id's were.
    ///
    /// - Parameters:
    ///   - writesDepth: `true` when the pass writes depth.
    ///   - test: How the pass tests depth.
    ///   - stencil: What the pass does with the stencil.
    /// - Returns: The state, made at setup.
    func depthState(writesDepth: Bool, test: DepthTest, stencil: StencilUse) -> any MTLDepthStencilState {
        stencilStates[stencil] ?? depthState(writesDepth: writesDepth, test: test)
    }

    /// Returns the description of a volume shadow pass's depth-stencil state (`RB_ShadowTessEnd`,
    /// `RB_ShadowFinish`).
    ///
    /// Every one tests depth at or in front. The volume's passes write no depth and add or take one where the
    /// depth test passes, as `GL_INCR` and `GL_DECR` do, stopping at 0 and 255. The darkening pass writes depth
    /// and draws where the stencil is not zero; the encoder's stencil reference stays 0. The hidden counts of
    /// `cg_shadows 5` (doc D-23) test strictly in front, so a volume's face lying on the model's own surface
    /// counts as hidden, and change the stencil where the test fails, stopping at 0 and 255.
    ///
    /// - Parameter use: The pass's use of the stencil; not ``StencilUse/none``.
    /// - Returns: The description.
    static func stencilDescriptor(_ use: StencilUse) -> MTLDepthStencilDescriptor {
        let stencil = MTLStencilDescriptor()
        stencil.readMask = 0xFF
        stencil.writeMask = 0xFF
        stencil.stencilFailureOperation = .keep
        stencil.depthFailureOperation = .keep
        stencil.depthStencilPassOperation = .keep
        stencil.stencilCompareFunction = .always
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.depthCompareFunction = Calibration.depthCompare
        descriptor.isDepthWriteEnabled = false
        switch use {
        case .none: break
        case .increment: stencil.depthStencilPassOperation = .incrementClamp
        case .decrement: stencil.depthStencilPassOperation = .decrementClamp
        case .shadowed:
            stencil.stencilCompareFunction = .notEqual
            descriptor.isDepthWriteEnabled = true
        case .incrementHidden:
            stencil.depthFailureOperation = .incrementClamp
            descriptor.depthCompareFunction = .less
        case .decrementHidden:
            stencil.depthFailureOperation = .decrementClamp
            descriptor.depthCompareFunction = .less
        }
        descriptor.frontFaceStencil = stencil
        descriptor.backFaceStencil = stencil
        descriptor.label = "Stencil \(use)"
        return descriptor
    }

    /// Compiles the pipelines of keys that have none yet.
    ///
    /// When the renderer's number of samples has changed, every pipeline compiled before is compiled again for
    /// the new count first, so the keys ``FrameEncoder`` prepares at setup (films, lights, shadows, flares) stay.
    ///
    /// - Parameter keys: The keys, as ``MaterialRegistry/takePendingPipelineKeys()`` gives them.
    /// - Throws: `EngineError.fatal` when the compiler fails, which means the shader or a descriptor is wrong.
    public func prepare(_ keys: some Sequence<PipelineKey>) throws(EngineError) {
        var wanted = Array(keys)
        if sampleCount != renderer.sampleCount {
            wanted += pipelines.keys
            pipelines.removeAll()
            sampleCount = renderer.sampleCount
        }
        if compilesPixelFog {
            wanted += wanted.compactMap { key in
                guard key.pixelFog == nil, let fade = PixelFog.fade(for: key) else { return nil }
                var variant = key
                variant.pixelFog = fade
                return variant
            }
            wanted.append(.pixelFogPass)
        }
        if compilesVolumeFog {
            wanted += wanted.compactMap(\.volumeVariant)
            wanted.append(.volumeFogPass)
        }
        for key in wanted where pipelines[key] == nil {
            do {
                pipelines[key] = try renderer.compiler.makeRenderPipelineState(descriptor: descriptor(for: key))
            } catch {
                throw EngineError.fatal("Couldn't compile the material pipeline \(key): \(error)")
            }
        }
    }

    /// Turns the compiling of per-pixel fog's pipelines on or off, and compiles them for the keys compiled so far
    /// when it turns on.
    ///
    /// The renderer calls it at each registration with the latched `r_fog`, while the back end is idle.
    ///
    /// - Parameter isOn: `true` when fog is worked out at each pixel.
    /// - Throws: `EngineError.fatal` when the compiler fails.
    public func setCompilesPixelFog(_ isOn: Bool) throws(EngineError) {
        guard isOn != compilesPixelFog else { return }
        compilesPixelFog = isOn
        if isOn { try prepare(Array(pipelines.keys)) }
    }

    /// Turns the compiling of volumetric fog's pipelines on or off, and compiles them for the keys compiled so far
    /// when it turns on.
    ///
    /// The renderer calls it at each registration with the latched `r_fog`, while the back end is idle.
    ///
    /// - Parameter isOn: `true` under volumetric fog.
    /// - Throws: `EngineError.fatal` when the compiler fails.
    public func setCompilesVolumeFog(_ isOn: Bool) throws(EngineError) {
        guard isOn != compilesVolumeFog else { return }
        compilesVolumeFog = isOn
        if isOn { try prepare(Array(pipelines.keys)) }
    }

    /// Returns the description of a key's pipeline.
    ///
    /// - Parameter key: The key.
    /// - Returns: The description: `materialVertex` and `materialFragment`, or with a per-pixel fog
    ///   `materialFogVertex` and `materialFogFragment`, or reading the froxel volume `materialVolumeVertex` and
    ///   `materialVolumeFragment`, or receiving model shadows `modelShadowVertex` and `modelShadowFragment`,
    ///   specialised for the key, and the key's blend on the one colour attachment.
    private func descriptor(for key: PipelineKey) -> MTL4RenderPipelineDescriptor {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        let shading =
            key.receivesModelShadows
            ? "modelShadow" : key.pixelFog == nil ? "material" : key.readsVolume ? "materialVolume" : "materialFog"
        vertexFunction.name = shading + "Vertex"
        vertexFunction.library = renderer.library
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.name = shading + "Fragment"
        fragmentFunction.library = renderer.library
        var alphaTest = UInt32(Self.alphaTestNumber(key.alphaTest))
        var multitexture = UInt32(Self.multitextureNumber(key.multitexture))
        let constants = MTLFunctionConstantValues()
        // Metal copies the values before the calls return.
        unsafe constants.setConstantValue(&alphaTest, type: .uint, index: 0)
        unsafe constants.setConstantValue(&multitexture, type: .uint, index: 1)
        if var fade = key.pixelFog?.rawValue {
            unsafe constants.setConstantValue(&fade, type: .uint, index: 2)
        }
        let specialised = MTL4SpecializedFunctionDescriptor()
        specialised.functionDescriptor = fragmentFunction
        specialised.constantValues = constants
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "Material \(key)"
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = specialised
        descriptor.rasterSampleCount = sampleCount
        let attachment = descriptor.colorAttachments[0]
        attachment?.pixelFormat = Self.colourFormat
        if key.blends {
            attachment?.blendingState = .enabled
            let source = Self.factor(key.sourceBlend ?? .one)
            let destination = Self.factor(key.destinationBlend ?? .zero)
            attachment?.sourceRGBBlendFactor = source
            attachment?.sourceAlphaBlendFactor = source
            attachment?.destinationRGBBlendFactor = destination
            attachment?.destinationAlphaBlendFactor = destination
        } else {
            attachment?.blendingState = .disabled
        }
        return descriptor
    }

    /// Returns where a depth-stencil state is in ``depthStates``.
    ///
    /// - Parameters:
    ///   - writesDepth: `true` when the stage writes depth.
    ///   - test: How the stage tests depth.
    /// - Returns: 0 to 5: three tests without writing, then the same three with writing.
    private static func depthStateIndex(writesDepth: Bool, test: DepthTest) -> Int {
        let testIndex =
            switch test {
            case .lessOrEqual: 0
            case .equal: 1
            case .disabled: 2
            }
        return (writesDepth ? 3 : 0) + testIndex
    }

    /// Returns the description of a depth-stencil state, with Metal's 0-to-1 depth compared as ``Calibration``
    /// says (`GL_State`, `tr_backend.c`).
    ///
    /// id turned the test off with `GLS_DEPTHTEST_DISABLE` and `glDisable(GL_DEPTH_TEST)`, which in OpenGL also
    /// stops depth being written, so a stage that tests nothing writes nothing whatever its depth mask.
    ///
    /// - Parameters:
    ///   - writesDepth: `true` to write depth.
    ///   - test: How depth is tested.
    /// - Returns: The description.
    private static func depthDescriptor(writesDepth: Bool, test: DepthTest) -> MTLDepthStencilDescriptor {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.isDepthWriteEnabled = writesDepth && test != .disabled
        descriptor.depthCompareFunction =
            switch test {
            case .lessOrEqual: Calibration.depthCompare
            case .equal: .equal
            case .disabled: .always
            }
        descriptor.label = "Depth \(writesDepth ? "write" : "keep") \(test)"
        return descriptor
    }
}
