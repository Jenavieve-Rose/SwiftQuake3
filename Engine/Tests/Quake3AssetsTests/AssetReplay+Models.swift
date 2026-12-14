// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport

extension AssetReplay {
    /// Returns the rows of a model's levels of detail.
    ///
    /// - Parameter levels: The model.
    /// - Returns: The number of levels, then each level's rows.
    static func rows(of levels: ModelLevels) -> [[String]] {
        [["levels", "\(levels.models.count)"]] + levels.models.flatMap(rows)
    }

    /// Returns the rows of one model.
    ///
    /// - Parameter model: The model.
    /// - Returns: Its counts with checksums of its frames and tags, then its parts.
    private static func rows(of model: MD3Model) -> [[String]] {
        var frames = ByteBuilder()
        for frame in model.frames {
            frames.append(frame.bounds.minimum)
            frames.append(frame.bounds.maximum)
            frames.append(frame.centre)
            frames.append(frame.radius)
            frames.append(text: frame.name, paddedTo: 16)
        }
        var tags = ByteBuilder()
        for tag in model.tags {
            tags.append(text: tag.name, paddedTo: 64)
            for vector in [tag.origin, tag.axis.forward, tag.axis.left, tag.axis.up] { tags.append(vector) }
        }
        let counts = "\(model.frames.count) \(model.tagCount) \(model.surfaces.count)"
        return [["model", "\(counts) \(frames.checksum) \(tags.checksum)"]] + model.surfaces.flatMap(rows)
    }

    /// Returns the rows of one part of a model.
    ///
    /// - Parameter surface: The part.
    /// - Returns: Its name, counts and checksums, its materials, and checksums of the first frame unpacked.
    private static func rows(of surface: ModelSurface) -> [[String]] {
        var coordinates = ByteBuilder()
        for pair in surface.textureCoordinates {
            coordinates.append(pair.x)
            coordinates.append(pair.y)
        }
        var packed = ByteBuilder()
        for vertex in surface.vertices {
            for axis in 0..<3 { packed.append(vertex.packedPosition[axis]) }
            packed.append(vertex.packedNormal)
        }
        var positions = ByteBuilder()
        var normals = ByteBuilder()
        for vertex in surface.vertices(inFrame: 0) {
            positions.append(vertex.position)
            normals.append(vertex.normal)
        }
        let counts = "\(surface.vertexCount) \(surface.indexes.count / 3)"
        let checksums = "\(surface.indexes.littleEndianChecksum) \(coordinates.checksum) \(packed.checksum)"
        return [["surface", "\(surface.name) \(counts) \(checksums)"]] + surface.materialNames.map { ["material", $0] }
            + [["frame0", "\(positions.checksum) \(normals.checksum)"]]
    }
}

extension ByteBuilder {
    /// The game's checksum of the bytes written so far.
    ///
    /// - Complexity: O(*n*), where *n* is the number of bytes.
    fileprivate var checksum: String { BlockChecksum.checksum(of: [UInt8](data)).eightHexadecimalDigits }

    /// Appends a vector's three numbers.
    ///
    /// - Parameter vector: The vector.
    fileprivate mutating func append(_ vector: Vector3) {
        for axis in 0..<3 { append(vector[axis]) }
    }
}
