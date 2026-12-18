// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

/// The view latch counts the pointer movement a frame hasn't seen, measured from the frame's own basis.
@Suite("View latch")
struct ViewLatchTests {
    @Test("Movement after the frame took its events turns its view by the client's rates")
    func turnsByLaterMovement() throws {
        let latch = ViewLatch()
        latch.addPointer(horizontal: 100, vertical: 100)
        latch.markTaken()
        latch.setRates(yaw: -0.1, pitch: 0.05)
        let basis = try #require(latch.basis())
        #expect(latch.turn(since: basis, limit: 5) == .zero)
        latch.addPointer(horizontal: 20, vertical: -10)
        #expect(latch.turn(since: basis, limit: 5) == SIMD2(-2, -0.5))
        // A later frame taking the movement doesn't take it from this frame's turn.
        latch.markTaken()
        #expect(latch.turn(since: basis, limit: 5) == SIMD2(-2, -0.5))
    }

    @Test("A large turn is held to the limit, and zero rates give no basis")
    func limitsAndOff() throws {
        let latch = ViewLatch()
        #expect(latch.basis() == nil)
        latch.setRates(yaw: 1, pitch: 0)
        let basis = try #require(latch.basis())
        latch.addPointer(horizontal: 400, vertical: 0)
        #expect(latch.turn(since: basis, limit: 5) == SIMD2(5, 0))
        latch.addPointer(horizontal: -800, vertical: 0)
        #expect(latch.turn(since: basis, limit: 5) == SIMD2(-5, 0))
        latch.setRates(yaw: 0, pitch: 0)
        #expect(latch.basis() == nil)
    }
}
