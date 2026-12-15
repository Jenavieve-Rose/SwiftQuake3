// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets

extension ColourSource {
    /// The source's number in id's `colorGen_t` (`tr_local.h`), which id compares when it only means the kind.
    ///
    /// ```swift
    /// ColourSource.wave(MaterialWave()).idNumber  // 8, CGEN_WAVEFORM
    /// ```
    var idNumber: Int {
        switch self {
        case .identityLighting: 1
        case .identity: 2
        case .entity: 3
        case .oneMinusEntity: 4
        case .exactVertex: 5
        case .vertex: 6
        case .oneMinusVertex: 7
        case .wave: 8
        case .lightingDiffuse: 9
        case .constant: 11
        }
    }
}

extension AlphaSource {
    /// The source's number in id's `alphaGen_t` (`tr_local.h`), which id compares when it only means the kind.
    ///
    /// ```swift
    /// AlphaSource.skip.idNumber  // 1, AGEN_SKIP
    /// ```
    var idNumber: Int {
        switch self {
        case .identity: 0
        case .skip: 1
        case .entity: 2
        case .oneMinusEntity: 3
        case .vertex: 4
        case .oneMinusVertex: 5
        case .lightingSpecular: 6
        case .wave: 7
        case .portal: 8
        case .constant: 9
        }
    }
}
