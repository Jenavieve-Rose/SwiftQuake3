// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

@Suite("EngineIdentity")
struct EngineIdentityTests {
    @Test("The behaviour target is Quake III Arena 1.32b on protocol 68")
    func matchesTheIDSourceRelease() {
        #expect(EngineIdentity.behaviourTarget == "Q3 1.32b")
        #expect(EngineIdentity.networkProtocolVersion == 68)
    }

    @Test("The banner names the product, the target and the protocol")
    func bannerReadsAsOneLine() {
        #expect(EngineIdentity.banner == "SwiftQuake3 (behaviour target Q3 1.32b, protocol 68)")
    }
}
