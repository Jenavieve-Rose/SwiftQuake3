// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_backend.c`.

import Quake3Assets
import Quake3Foundation

extension FramePlanner {
    /// Adds a picture to the batch, starting a new one for another material (`RB_StretchPic`).
    ///
    /// - Parameter picture: The picture.
    /// - Throws: `EngineError.drop` from drawing a full batch.
    mutating func add(_ picture: StretchPicture) throws(EngineError) {
        if !isTwoDimensional {
            // RB_SetGL2D.
            isTwoDimensional = true
            time = Float(milliseconds()) * 0.001
        }
        // id compares with the batch's material after remapping, so a remapped one starts a batch every time.
        if picture.material != batchMaterial {
            try endBatch()
            begin(picture.material)
        }
        if batchVertices.count + 4 >= Self.batchVertexCapacity || batchIndices.count + 6 >= Self.batchIndexCapacity {
            // RB_CHECKOVERFLOW.
            try endBatch()
            if let material = batchMaterial { begin(material) }
        }
        let first = UInt32(batchVertices.count)
        batchIndices += [first + 3, first + 0, first + 2, first + 2, first + 0, first + 1]
        let rectangle = picture.rectangle
        let st = picture.textureCoordinates
        let corners: [(SIMD2<Float>, SIMD2<Float>)] = [
            (SIMD2(rectangle.x, rectangle.y), SIMD2(st.x, st.y)),
            (SIMD2(rectangle.x + rectangle.z, rectangle.y), SIMD2(st.z, st.y)),
            (SIMD2(rectangle.x + rectangle.z, rectangle.y + rectangle.w), SIMD2(st.z, st.w)),
            (SIMD2(rectangle.x, rectangle.y + rectangle.w), SIMD2(st.x, st.w)),
        ]
        for (place, coordinates) in corners {
            batchVertices.append(
                SurfaceVertex(
                    position: Vector3(place.x, place.y, 0), normal: .zero, texture: coordinates, colour: colour))
        }
    }
}
