// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets

/// Packs a batch's lightmaps into square atlas pages (design doc 10.1).
///
/// id gave each lightmap a texture of its own (`R_LoadLightmaps`, `tr_bsp.c`); materials still name them so, by
/// handle, and ``TextureCache`` points each handle at its page with a ``TextureWindow``. Lightmaps of one size
/// share pages, in the batch's order, filling rows from the top left. A page has a power of two of cells along
/// each side, the fewest that hold what is left, up to ``TextureCache/atlasSide`` texels. Only a single-level,
/// square, power-of-two lightmap is packed; any other texture keeps its own.
///
/// ```swift
/// let atlas = LightmapAtlas(uploads, largestSide: 2_048)
/// atlas.pageSides  // [512] for ten 128 × 128 lightmaps
/// ```
struct LightmapAtlas {
    /// Where one lightmap goes.
    struct Cell: Equatable {
        /// The page, as an index of ``LightmapAtlas/pageSides``.
        let page: Int

        /// The cell's top-left texel in the page.
        let origin: SIMD2<Int>

        /// The window the fragment stage reads the lightmap through.
        let window: TextureWindow
    }

    /// The width and height of each page, in texels.
    private(set) var pageSides: [Int] = []

    /// The cell of each packed lightmap.
    private(set) var cells: [TextureHandle: Cell] = [:]

    /// Packs the lightmaps of a batch.
    ///
    /// - Parameters:
    ///   - uploads: The batch, in the order the textures were made.
    ///   - largestSide: The largest page side, in texels.
    init(_ uploads: [(TextureHandle, TextureUpload)], largestSide: Int) {
        var groups: [Int: [TextureHandle]] = [:]
        for (handle, upload) in uploads where Self.isPackable(upload, largestSide: largestSide) {
            groups[upload.levels[0].width, default: []].append(handle)
        }
        for (side, handles) in groups.sorted(by: { $0.key < $1.key }) {
            pack(handles, side: side, largestSide: largestSide)
        }
    }

    /// Returns whether a texture can go in a page.
    ///
    /// - Parameters:
    ///   - upload: The texture's levels.
    ///   - largestSide: The largest page side.
    /// - Returns: `true` for a lightmap of one square level whose side is a power of two no larger than a page.
    static func isPackable(_ upload: TextureUpload, largestSide: Int) -> Bool {
        guard upload.isLightmap, upload.levels.count == 1, let level = upload.levels.first else { return false }
        return level.width == level.height && level.width > 0 && level.width.nonzeroBitCount == 1
            && level.width <= largestSide
    }

    /// Places lightmaps of one size into as many pages as they need.
    ///
    /// - Parameters:
    ///   - handles: The lightmaps, in order.
    ///   - side: Their width and height.
    ///   - largestSide: The largest page side.
    private mutating func pack(_ handles: [TextureHandle], side: Int, largestSide: Int) {
        let mostAcross = largestSide / side
        var start = 0
        while start < handles.count {
            let remaining = handles.count - start
            var across = 1
            while across * across < remaining && across < mostAcross { across *= 2 }
            let count = min(across * across, remaining)
            let page = pageSides.count
            pageSides.append(across * side)
            for slot in 0..<count {
                let cell = SIMD2(slot % across, slot / across)
                cells[handles[start + slot]] = Cell(
                    page: page, origin: cell &* side, window: TextureWindow(cell: cell, across: across, side: side))
            }
            start += count
        }
    }
}
