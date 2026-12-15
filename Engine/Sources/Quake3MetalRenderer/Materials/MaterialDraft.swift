// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation

/// The cvars that change how materials are finished.
///
/// ``MaterialRegistry`` reads them each time it makes a material. Their defaults are `tr_init.c`'s.
///
/// ```swift
/// var settings = MaterialSettings()
/// settings.usesVertexLighting = true  // r_vertexLight 1
/// ```
public struct MaterialSettings: Equatable, Sendable {
    /// A Boolean value that indicates whether stages marked `detail` are kept (`r_detailtextures`).
    public var usesDetailTextures = true

    /// A Boolean value that indicates whether materials are cut to one stage lit by vertices (`r_vertexLight`).
    public var usesVertexLighting = false

    /// A Boolean value that indicates whether the user interface covers the screen, which keeps every stage when
    /// ``usesVertexLighting`` is on (`r_uifullscreen`).
    public var isUserInterfaceFullScreen = false

    /// A Boolean value that indicates whether id's back end left its fast paths unused (`r_ignoreFastPath`).
    public var ignoresFastPaths = true

    /// Creates the defaults.
    public init() {}
}

/// A stage slot of a material being made: id's `stages[i]`, with its `active` flag.
///
/// id works on eight slots, and an inactive slot can still hold a stage that later steps read, so the draft keeps
/// all eight as they are.
struct StageSlot: Equatable {
    /// A slot as `Com_Memset` leaves it.
    static let empty = StageSlot()

    /// A Boolean value that indicates whether the stage is drawn.
    var isActive = false

    /// The stage.
    var stage = CompiledStage()
}

/// A material while it is made: id's global `shader` and `stages` in `tr_shader.c`.
///
/// ``MaterialRegistry`` fills one from a script or an image, then ``finish(settings:notices:)`` does what
/// `FinishShader` did before `GeneratePermanentShader` copies it.
struct MaterialDraft {
    /// The most stages a material has (`MAX_SHADER_STAGES`).
    static let slotCount = 8

    /// The material, without its stages.
    var material: Material

    /// The eight stage slots.
    var slots = Array(repeating: StageSlot.empty, count: slotCount)

    /// A Boolean value that indicates whether the material is a sky (`isSky`).
    var isSky = false

    /// Creates an empty draft.
    ///
    /// - Parameters:
    ///   - name: The material's name, without the extension.
    ///   - lightmap: The light it is made for.
    ///   - handle: The handle it will have.
    init(name: String, lightmap: LightmapSelection, handle: MaterialHandle) {
        material = Material(handle: handle, name: name, lightmap: lightmap)
    }

    /// Finishes the material (`FinishShader`, `tr_shader.c`).
    ///
    /// Fills in each stage's coordinates, works out the sort order and the fog's colour adjustment, cuts the
    /// stages for vertex lighting, folds two stages into one where it can, and chooses the back end's path. The
    /// stages it leaves are copied as `GeneratePermanentShader` did: up to the first inactive slot.
    ///
    /// - Parameters:
    ///   - settings: The cvars.
    ///   - notices: The console, which gets what id printed.
    mutating func finish(settings: MaterialSettings, notices: inout [ConsoleNotice]) {
        if isSky { material.sort = MaterialSort.sky }
        if material.hasPolygonOffset, material.sort == 0 { material.sort = MaterialSort.decal }
        var count = 0
        var hasLightmapStage = false
        while count < Self.slotCount, slots[count].isActive {
            defer { count += 1 }
            if slots[count].stage.bundle.textures.isEmpty {
                notices.append(ConsoleNotice("Shader \(material.name) has a stage with no image\n"))
                slots[count].isActive = false
                continue
            }
            if slots[count].stage.isDetail, !settings.usesDetailTextures {
                dropDetail(at: count)
                continue
            }
            finishCoordinates(at: count, hasLightmapStage: &hasLightmapStage)
            sortByBlending(at: count)
        }
        if material.sort == 0 { material.sort = MaterialSort.opaque }
        if count > 1, settings.usesVertexLighting, !settings.isUserInterfaceFullScreen {
            collapseForVertexLighting()
            count = 1
            hasLightmapStage = false
        }
        if count > 1, collapseMultitexture() { count -= 1 }
        if case .index = material.lightmap, !hasLightmapStage {
            let text = "WARNING: shader '\(material.name)' has lightmap but no lightmap stage!\n"
            notices.append(ConsoleNotice(text, isForDevelopers: true))
            material.lightmap = .none
        }
        material.unfoggedPassCount = count
        if count == 0 { material.sort = MaterialSort.fog }
        material.iterator = iterator(settings: settings)
        if material.sort <= MaterialSort.opaque {
            material.fogPass = .equal
        } else if material.contentFlags.contains(.fog) {
            material.fogPass = .lessOrEqual
        }
        material.stages = slots.prefix(count).prefix { $0.isActive }.map(\.stage)
    }

    /// Takes out a detail stage, as `FinishShader` did when `r_detailtextures` is 0.
    ///
    /// id moves the later slots down one and then clears the slot after this one, which by then holds the stage
    /// two places on: that stage is lost, and the stage that moved here is never finished, because the loop
    /// goes on to the cleared slot and stops.
    ///
    /// - Parameter index: The detail stage's slot.
    private mutating func dropDetail(at index: Int) {
        guard index < Self.slotCount - 1 else { return }
        for slot in index..<(Self.slotCount - 1) { slots[slot] = slots[slot + 1] }
        slots[index + 1] = .empty
    }

    /// Gives a stage without coordinates the lightmap's or the surface's.
    ///
    /// - Parameters:
    ///   - index: The stage's slot.
    ///   - hasLightmapStage: Set to `true` when the stage is a lightmap.
    private mutating func finishCoordinates(at index: Int, hasLightmapStage: inout Bool) {
        let isLightmap = slots[index].stage.bundle.isLightmap
        if slots[index].stage.bundle.coordinates == nil {
            slots[index].stage.bundle.coordinates = isLightmap ? .lightmap : .surface
        }
        if isLightmap { hasLightmapStage = true }
    }

    /// Works out a blended stage's fog adjustment, and the material's sort order when the first stage blends too.
    ///
    /// - Parameter index: The stage's slot.
    private mutating func sortByBlending(at index: Int) {
        let stage = slots[index].stage
        guard stage.blends, slots[0].stage.blends else { return }
        switch (stage.sourceBlend, stage.destinationBlend) {
        case (.one, .one), (.zero, .oneMinusSourceColour): slots[index].stage.fogAdjustment = .modulateRGB
        case (.sourceAlpha, .oneMinusSourceAlpha): slots[index].stage.fogAdjustment = .modulateAlpha
        case (.one, .oneMinusSourceAlpha): slots[index].stage.fogAdjustment = .modulateRGBA
        default: break
        }
        // A portal or a sky keeps its order.
        if material.sort == 0 {
            material.sort = stage.writesDepth ? MaterialSort.seeThrough : MaterialSort.blend
        }
    }

    /// Returns the back end's path for the material (`ComputeStageIteratorFunc`).
    ///
    /// - Parameter settings: The cvars, for `r_ignoreFastPath`.
    /// - Returns: The path.
    private func iterator(settings: MaterialSettings) -> StageIterator {
        if isSky { return .sky }
        if settings.ignoresFastPaths { return .generic }
        let first = slots[0].stage
        guard material.unfoggedPassCount == 1, first.alpha == .identity, first.bundle.coordinates == .surface,
            !material.hasPolygonOffset, material.deforms.isEmpty
        else { return .generic }
        if first.colour == .lightingDiffuse, material.multitexture == nil { return .vertexLitTexture }
        if first.colour == .identity, first.secondBundle?.coordinates == .lightmap, material.multitexture != nil {
            return .lightmappedMultitexture
        }
        return .generic
    }
}
