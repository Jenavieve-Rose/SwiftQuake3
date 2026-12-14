// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Host
import Testing

/// The event queue, and errors that come too fast.
@Suite("Events and errors")
struct EventTests {
    /// Makes an event that can be told apart by its time.
    ///
    /// - Parameter time: The time.
    /// - Returns: A mouse event.
    private func event(at time: Int32) -> SystemEvent {
        SystemEvent(time: time, kind: .mouseMoved(horizontal: 1, vertical: -1))
    }

    @Test("Events come out in the order they went in")
    func keepsOrder() {
        var queue = EventQueue()
        let events = [
            SystemEvent(time: 1, kind: .key(.mouse1, isDown: true)),
            SystemEvent(time: 2, kind: .character(UInt8(ascii: "a"))),
            SystemEvent(time: 3, kind: .joystickAxis(0, value: -127)),
            SystemEvent(time: 4, kind: .consoleLine("status")),
        ]
        for event in events { queue.post(event) }
        let taken = [queue.next(), queue.next(), queue.next(), queue.next(), queue.next()]
        #expect(taken == events + [nil])
    }

    @Test("A full queue drops its oldest event and warns once until it has room again")
    func dropsOldest() {
        var queue = EventQueue()
        for time in 0..<1024 { queue.post(event(at: Int32(time))) }
        let full = queue.takeWarning()
        #expect(full == nil)
        queue.post(event(at: 1024))
        queue.post(event(at: 1025))
        let warnings = [queue.takeWarning(), queue.takeWarning()]
        #expect(warnings == ["WARNING: Com_PushEvent overflow\n", nil])
        #expect(queue.count == 1024)
        let oldest = [queue.next(), queue.next()]
        #expect(oldest.map { $0?.time } == [2, 3])
        // Two fit now, and the third is over the limit again.
        for time in 1026..<1028 { queue.post(event(at: Int32(time))) }
        let none = queue.takeWarning()
        #expect(none == nil)
        queue.post(event(at: 1028))
        let again = queue.takeWarning()
        #expect(again != nil)
    }

    @Test("The fourth error in a row within 100 ms each is fatal (Com_Error)")
    func escalatesErrors() {
        var guardian = ErrorEscalation()
        let error = EngineError.drop("bad map")
        let close = [1000, 1099, 1150, 1200, 1250].map { guardian.escalate(error, at: $0) }
        #expect(close == [error, error, error, error, .fatal("bad map")])
        // A pause of 100 ms starts the count again.
        let later = [1350, 1400, 1450, 1500, 1501].map { guardian.escalate(error, at: $0) }
        #expect(later == [error, error, error, error, .fatal("bad map")])
    }
}
