// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3VM

extension GameClient {
    /// Answers the cgame's calls of the renderer, through ``SceneRenderer`` (`CL_CgameSystemCalls`, `cl_cgame.c`).
    ///
    /// `trap_R_RegisterFont` goes on to clear the scene, because id's `case` has no `return`.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the renderer stops the level; `VMError.Reason` for an address outside the memory.
    func performRendererCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .loadWorld: try renderer.loadWorld(try arguments.string(0, in: memory))
        case .registerModel: return renderer.registerModel(try arguments.string(0, in: memory))
        case .registerSkin: return renderer.registerSkin(try arguments.string(0, in: memory))
        case .registerShader: return renderer.registerShader(try arguments.string(0, in: memory), hasMipmaps: true)
        case .registerShaderWithoutMipmaps:
            return renderer.registerShader(try arguments.string(0, in: memory), hasMipmaps: false)
        case .registerFont:
            let font = renderer.registerFont(
                named: try arguments.string(0, in: memory), pointSize: arguments.integer(1, in: memory))
            if let font { try memory.writeBytes(font, at: try arguments.address(2, in: memory)) }
            renderer.clearScene()
        case .clearScene: renderer.clearScene()
        case .addEntity:
            let bytes = try memory.readBytes(at: try arguments.address(0, in: memory), count: RenderEntity.size)
            renderer.addEntity(RenderEntity(words: bytes))
        case .addPolygon, .addPolygons: try addPolygons(call, arguments, in: memory)
        case .addLight, .addAdditiveLight:
            renderer.addLight(
                at: try memory.vector(at: try arguments.address(0, in: memory)),
                intensity: arguments.float(1, in: memory),
                colour: Vector3(
                    arguments.float(2, in: memory), arguments.float(3, in: memory), arguments.float(4, in: memory)),
                isAdditive: call == .addAdditiveLight)
        case .renderScene:
            let bytes = try memory.readBytes(at: try arguments.address(0, in: memory), count: RenderView.size)
            renderer.renderScene(RenderView(words: bytes))
        case .setColour:
            guard let address = arguments.optionalAddress(0, in: memory) else {
                renderer.setColour(nil)
                return 0
            }
            var words = MemoryWords(try memory.readBytes(at: address, count: 16))
            renderer.setColour(SIMD4(words.float(), words.float(), words.float(), words.float()))
        case .drawStretchPicture:
            renderer.drawStretchPicture(
                x: arguments.float(0, in: memory), y: arguments.float(1, in: memory),
                width: arguments.float(2, in: memory), height: arguments.float(3, in: memory),
                textureCoordinates: SIMD4(
                    arguments.float(4, in: memory), arguments.float(5, in: memory), arguments.float(6, in: memory),
                    arguments.float(7, in: memory)),
                shader: arguments.integer(8, in: memory))
        default: return try performRendererQuestion(call, arguments, in: &memory)
        }
        return 0
    }

    /// Answers the cgame's calls that ask the renderer something.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func performRendererQuestion(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws(VMError.Reason) -> Int32 {
        switch call {
        case .markFragments: return try markFragments(arguments, in: &memory)
        case .lightForPoint:
            let light = renderer.light(at: try memory.vector(at: try arguments.address(0, in: memory)))
            try memory.writeVector(light.ambient, at: try arguments.address(1, in: memory))
            try memory.writeVector(light.directed, at: try arguments.address(2, in: memory))
            try memory.writeVector(light.direction, at: try arguments.address(3, in: memory))
            return light.isFound ? 1 : 0
        case .modelBounds:
            let bounds = renderer.bounds(ofModel: arguments.integer(0, in: memory))
            try memory.writeVector(bounds.minimum, at: try arguments.address(1, in: memory))
            try memory.writeVector(bounds.maximum, at: try arguments.address(2, in: memory))
        case .interpolateTag:
            let tag = renderer.interpolateTag(
                of: arguments.integer(1, in: memory), from: arguments.integer(2, in: memory),
                to: arguments.integer(3, in: memory), fraction: arguments.float(4, in: memory),
                named: try arguments.string(5, in: memory))
            try memory.writeBytes(tag.orientation.words, at: try arguments.address(0, in: memory))
            return tag.isFound ? 1 : 0
        case .remapShader:
            renderer.remapShader(
                try arguments.string(0, in: memory), to: try arguments.string(1, in: memory),
                offset: try arguments.string(2, in: memory))
        case .entityToken:
            let capacity = arguments.count(1, in: memory)
            let token = renderer.nextEntityToken(capacity: capacity)
            try memory.writeString(token.token, at: try arguments.address(0, in: memory), capacity: capacity)
            return token.isFound ? 1 : 0
        case .isInPotentiallyVisibleSet:
            return renderer.isInPotentiallyVisibleSet(
                try memory.vector(at: try arguments.address(0, in: memory)),
                try memory.vector(at: try arguments.address(1, in: memory))) ? 1 : 0
        default: break
        }
        return 0
    }

    /// Adds polygons from the cgame's memory to the scene (`RE_AddPolyToScene`).
    ///
    /// The arguments are the shader, the number of vertices of each polygon, the vertices and, for
    /// `trap_R_AddPolysToScene`, the number of polygons; `trap_R_AddPolyToScene` adds one.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Throws: `VMError.Reason` for vertices outside the memory.
    private func addPolygons(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: borrowing VMMemory
    ) throws(VMError.Reason) {
        let vertexCount = arguments.integer(1, in: memory)
        let count = call == .addPolygon ? 1 : arguments.integer(3, in: memory)
        let total = max(Int(vertexCount) * Int(count), 0)
        var words = MemoryWords(
            try memory.readBytes(at: try arguments.address(2, in: memory), count: total * PolygonVertex.size))
        let vertices = (0..<total).map { _ in PolygonVertex(reading: &words) }
        renderer.addPolygons(
            shader: arguments.integer(0, in: memory), vertexCount: vertexCount, vertices: vertices, count: count)
    }

    /// Projects a mark onto the world and writes the fragments (`R_MarkFragments`).
    ///
    /// The arguments are the number of points, the points, the projection, the room for points, the buffer for
    /// them, the room for fragments and the buffer for them.
    ///
    /// - Parameters:
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The number of fragments.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func markFragments(
        _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws(VMError.Reason) -> Int32 {
        let pointCount = max(arguments.count(0, in: memory), 0)
        var words = MemoryWords(try memory.readBytes(at: try arguments.address(1, in: memory), count: pointCount * 12))
        let points = (0..<pointCount).map { _ in words.vector() }
        let answer = renderer.markFragments(
            points: points, projection: try memory.vector(at: try arguments.address(2, in: memory)),
            maximumPoints: arguments.integer(3, in: memory), maximumFragments: arguments.integer(5, in: memory))
        var writer = WordWriter()
        for point in answer.points { writer.append(point) }
        if !answer.points.isEmpty { try memory.writeBytes(writer.bytes, at: try arguments.address(4, in: memory)) }
        writer = WordWriter()
        for fragment in answer.fragments {
            writer.append(fragment.firstPoint)
            writer.append(fragment.pointCount)
        }
        if !answer.fragments.isEmpty { try memory.writeBytes(writer.bytes, at: try arguments.address(6, in: memory)) }
        return Int32(answer.fragments.count)
    }
}
