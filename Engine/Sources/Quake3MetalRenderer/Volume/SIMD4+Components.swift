// SPDX-License-Identifier: GPL-2.0-or-later
import simd

extension SIMD4 {
    /// The first three components, as Metal's `.xyz` swizzle reads them.
    ///
    /// The froxel structures pack a vector in x, y and z and a separate value in w (``FroxelUniforms``,
    /// ``FroxelFog``, ``FroxelLight``); the reference reads the vector part with this, as the shaders do.
    ///
    /// ```swift
    /// let origin = SIMD4<Float>(1, 2, 3, 40).xyz  // (1, 2, 3)
    /// ```
    var xyz: SIMD3<Scalar> { SIMD3(x, y, z) }
}
