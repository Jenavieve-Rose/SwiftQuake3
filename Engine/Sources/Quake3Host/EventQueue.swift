// SPDX-License-Identifier: GPL-2.0-or-later

/// The events waiting for the host, in the order they were posted (`Com_PushEvent`, `common.c`).
///
/// The queue is a plain value that its owner keeps to itself. Input from another thread reaches it as
/// ``SystemEvent`` values that the owner posts.
///
/// ```swift
/// var queue = EventQueue()
/// queue.post(SystemEvent(time: 16, kind: .consoleLine("status")))
/// while let event = queue.next() { handle(event) }
/// ```
public struct EventQueue: Sendable {
    /// The most events that wait (`MAX_PUSHED_EVENTS`, `common.c`).
    public static let capacity = 1024

    /// The events, in a ring that starts at `first`.
    private var events: [SystemEvent?] = Array(repeating: nil, count: capacity)

    /// The position of the oldest event.
    private var first = 0

    /// The number of events waiting.
    public private(set) var count = 0

    /// A Boolean value that indicates whether events are being dropped, and that this was reported.
    private var isOverflowing = false

    /// The warning to print, until it is taken.
    private var warning: String?

    /// Creates an empty queue.
    public init() {}

    /// Adds an event, in place of the oldest one when the queue is full.
    ///
    /// ```swift
    /// queue.post(event)
    /// ```
    ///
    /// - Parameter event: The event.
    public mutating func post(_ event: SystemEvent) {
        if count == Self.capacity {
            // Only the first drop is reported, because printing takes time that loses more events.
            if !isOverflowing { warning = "WARNING: Com_PushEvent overflow\n" }
            isOverflowing = true
            _ = next()
        } else {
            isOverflowing = false
        }
        events[(first + count) % Self.capacity] = event
        count += 1
    }

    /// Takes the oldest event.
    ///
    /// ```swift
    /// while let event = queue.next() { handle(event) }
    /// ```
    ///
    /// - Returns: The event, or `nil` when none is waiting.
    public mutating func next() -> SystemEvent? {
        guard count > 0 else { return nil }
        defer {
            events[first] = nil
            first = (first + 1) % Self.capacity
            count -= 1
        }
        return events[first]
    }

    /// Takes the warning that events were dropped.
    ///
    /// ```swift
    /// if let warning = queue.takeWarning() { host.print(warning) }
    /// ```
    ///
    /// - Returns: The line to print, or `nil` when nothing was dropped since the last warning.
    public mutating func takeWarning() -> String? {
        defer { warning = nil }
        return warning
    }
}
