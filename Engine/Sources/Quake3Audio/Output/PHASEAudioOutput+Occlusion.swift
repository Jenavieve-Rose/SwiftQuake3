// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import ModelIO
import PHASE
import Quake3Foundation

extension PHASEAudioOutput {
    /// Loads or removes the world's walls, then attaches or detaches them as occlusion is turned on or off.
    ///
    /// The walls are one PHASE occluder holding one concrete shape made of every solid brush's mesh. They block
    /// sound only in spatial mode with `s_occlusion` on; classic mode keeps 1.32b's dry, unblocked sound.
    ///
    /// - Parameter frame: The director's frame.
    func playWorld(_ frame: AudioFrame) {
        switch frame.worldChange {
        case .load(let geometry):
            removeWorld()
            worldOccluder = makeOccluder(for: geometry)
        case .unload:
            removeWorld()
        case nil:
            break
        }
        guard let occluder = worldOccluder else { return }
        let wanted = mode == .spatial && frame.settings.isOcclusionEnabled
        if wanted, !isOccluderAttached {
            isOccluderAttached = (try? engine.rootObject.addChild(occluder)) != nil
        } else if !wanted, isOccluderAttached {
            engine.rootObject.removeChild(occluder)
            isOccluderAttached = false
        }
    }

    /// Removes the world's occluder, attached or not.
    func removeWorld() {
        if let occluder = worldOccluder, isOccluderAttached { engine.rootObject.removeChild(occluder) }
        worldOccluder = nil
        isOccluderAttached = false
    }

    /// Returns an occluder for the world's walls, or `nil` when there are none or PHASE refuses the mesh.
    ///
    /// The corners go into PHASE's space in metres (``AudioSpace``); that change of axes is a rotation, so the
    /// triangles keep their winding.
    ///
    /// - Parameter geometry: The walls.
    /// - Returns: The occluder, not yet attached.
    func makeOccluder(for geometry: OccluderGeometry) -> PHASEOccluder? {
        guard let mesh = Self.modelMesh(of: geometry) else { return nil }
        let material = PHASEMaterial(engine: engine, preset: .concrete)
        let shape = PHASEShape(engine: engine, mesh: mesh, materials: [material])
        return PHASEOccluder(engine: engine, shapes: [shape])
    }

    /// Returns every mesh of the geometry as one ModelIO mesh of triangles, positions in PHASE's metres.
    ///
    /// - Parameter geometry: The walls.
    /// - Returns: The mesh, or `nil` when there are no triangles.
    static func modelMesh(of geometry: OccluderGeometry) -> MDLMesh? {
        var positions: [UInt8] = []
        var indices: [UInt8] = []
        var vertexCount: UInt32 = 0
        var indexCount = 0
        for mesh in geometry.meshes {
            for position in mesh.positions {
                for value in [
                    AudioSpace.position(position).x, AudioSpace.position(position).y, AudioSpace.position(position).z,
                ] {
                    positions += littleEndianBytes(value.bitPattern)
                }
            }
            for index in mesh.triangles { indices += littleEndianBytes(index + vertexCount) }
            vertexCount += UInt32(mesh.positions.count)
            indexCount += mesh.triangles.count
        }
        guard indexCount > 0 else { return nil }
        let allocator = MDLMeshBufferDataAllocator()
        let vertexBuffer = allocator.newBuffer(with: Data(positions), type: .vertex)
        let indexBuffer = allocator.newBuffer(with: Data(indices), type: .index)
        let submesh = MDLSubmesh(
            indexBuffer: indexBuffer, indexCount: indexCount, indexType: .uInt32, geometryType: .triangles,
            material: nil)
        let descriptor = MDLVertexDescriptor()
        descriptor.attributes[0] = MDLVertexAttribute(
            name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
        descriptor.layouts[0] = MDLVertexBufferLayout(stride: 12)
        return MDLMesh(
            vertexBuffers: [vertexBuffer], vertexCount: Int(vertexCount), descriptor: descriptor,
            submeshes: [submesh])
    }

    /// Returns a 32-bit value's four bytes, least significant first.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bytes.
    static func littleEndianBytes(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    /// A Boolean value that indicates whether the world's walls are attached and block sound.
    public var isOccluding: Bool { isOccluderAttached }

    /// A Boolean value that indicates whether the output holds walls for the world, attached or not.
    public var hasWorld: Bool { worldOccluder != nil }
}
