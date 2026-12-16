// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Testing

@testable import Quake3Client

/// A scripted session at the menus: what a player does, step by step, on the same clock for either user interface.
///
/// T13.8 plays one session through the retail `ui.qvm` and through the native port (`vm_ui 0`), and compares what
/// each makes the client do (``MenuSessionReplay``). A session is a list of ``MenuSessionStep``s; the client starts
/// first, as `CL_Init` starts the user interface. Each chunk of 13.7 adds its sessions to ``MenuSession/all``,
/// with the chunk that must be ported for it to pass: a session whose chunk is not yet ported is disabled.
///
/// ```swift
/// let session = MenuSession(
///     "the cursor moves", chunk: "13.7a",
///     steps: [.catchers(2), .frame(16), .mouse(x: 40, y: 25), .frame(16)])
/// ```
struct MenuSession: Sendable, CustomTestStringConvertible {
    /// What the session does, which names it in the test report.
    let name: String

    /// The chunk of 13.7 that ports what the session reaches, such as `13.7b`.
    let chunk: String

    /// The steps, in order.
    let steps: [MenuSessionStep]

    /// Creates a session.
    ///
    /// - Parameters:
    ///   - name: What the session does.
    ///   - chunk: The chunk of 13.7 that ports what it reaches.
    ///   - steps: The steps, in order.
    init(_ name: String, chunk: String, steps: [MenuSessionStep]) {
        self.name = name
        self.chunk = chunk
        self.steps = steps
    }

    /// The session's name and chunk, for the test report.
    var testDescription: String { "\(name) (\(chunk))" }
}

/// One thing a player or the client does in a ``MenuSession``.
///
/// Each step is what the client would do for a real event, through the same entry points: keys, characters and
/// mouse movement go through the client's input, console lines through its command buffer, and frames through
/// `runFrame`, which draws the screen. Six steps stand in for the host and the server: ``catchers(_:)`` sets who
/// takes the keys, ``connection(_:)`` sets the connection's state, ``connecting(server:packets:message:news:)``
/// what the client knows of the server it connects to, ``variable(_:_:)`` sets a variable as the engine does,
/// ``configurationString(_:_:)`` sets what the server would have sent, and ``export(_:_:)`` calls one of the
/// module's exports and records its answer.
enum MenuSessionStep: Sendable, CustomStringConvertible {
    /// Runs `count` client frames of `milliseconds` each, running the command buffer before each.
    case frame(_ milliseconds: Int32, count: Int = 1)

    /// Presses or releases a key at the client's time.
    case key(KeyCode, isDown: Bool)

    /// Types a character, as the system's text input gives it.
    case character(UInt8)

    /// Moves the mouse by `x` and `y` of its own steps.
    case mouse(x: Int32, y: Int32)

    /// Adds a line to the command buffer and runs the buffer, as typing it at the console does.
    case console(String)

    /// Asks the user interface for a menu, as the client does (`UI_SET_ACTIVE_MENU`).
    case menu(Int32)

    /// Sets the key catchers' bits, as a menu opening would; for sessions that run before any menu is ported.
    case catchers(Int32)

    /// Sets the client's connection state, for sessions that run before any menu is ported.
    ///
    /// A disconnected client asks for the main menu at every frame with no menu open; a session that must not
    /// open one plays in `.cinematic`, whose screen draws nothing beneath the menus.
    case connection(ConnectionState)

    /// Sets what the client knows of the server it connects to, as connecting and the master server's news
    /// would: the address typed, the connection packets sent, the server's last message and the news's info
    /// string, which the connection screen draws.
    case connecting(server: String, packets: Int32, message: String, news: String)

    /// Calls the user interface's export with a number (`uiExport_t`, unknown numbers included) with its arguments
    /// and records the answer.
    case export(Int32, [Int32])

    /// Sets a variable as the engine does, read-only ones included, such as `sv_running` for a local server.
    case variable(String, String)

    /// Sets a configuration string of the game state, as a server's game state or change would.
    case configurationString(Int, String)

    /// The step as one line of the comparison.
    var description: String {
        switch self {
        case .frame(let milliseconds, let count): "frame \(milliseconds) x\(count)"
        case .key(let key, let isDown): "key \(key.rawValue) \(isDown ? "down" : "up")"
        case .character(let character): "character \(character)"
        case .mouse(let x, let y): "mouse \(x) \(y)"
        case .console(let line): "console \(line)"
        case .menu(let menu): "menu \(menu)"
        case .catchers(let bits): "catchers \(bits)"
        case .connection(let state): "connection \(state)"
        case .connecting(let server, let packets, let message, let news):
            "connecting \(server) \(packets) \(message) \(news)"
        case .export(let number, let arguments): "export \(number) \(arguments)"
        case .variable(let name, let value): "variable \(name) \(value)"
        case .configurationString(let index, let text): "configstring \(index) \(text)"
        }
    }

    /// Returns the steps that press a key and release it.
    ///
    /// ```swift
    /// let steps = MenuSessionStep.press(.escape) + [.frame(16)]
    /// ```
    ///
    /// - Parameter key: The key.
    /// - Returns: The key's press, then its release.
    static func press(_ key: KeyCode) -> [MenuSessionStep] { [.key(key, isDown: true), .key(key, isDown: false)] }

    /// Returns the step that calls an export and records its answer.
    ///
    /// ```swift
    /// let step = MenuSessionStep.call(.isFullscreen)
    /// ```
    ///
    /// - Parameters:
    ///   - export: The export.
    ///   - arguments: Its arguments.
    /// - Returns: The ``export(_:_:)`` step.
    static func call(_ export: UserInterfaceExport, _ arguments: Int32...) -> MenuSessionStep {
        .export(export.rawValue, arguments)
    }

    /// Returns the steps that type a text, one character at a time.
    ///
    /// - Parameter text: The text, one game byte per character.
    /// - Returns: A ``character(_:)`` step for each byte.
    static func type(_ text: String) -> [MenuSessionStep] { text.utf8.map { .character($0) } }

    /// Returns the steps that put the mouse cursor at a place on the 640 by 480 layout.
    ///
    /// Mouse steps move the cursor by an amount, so the cursor is first pushed into the top left corner, where
    /// the screen's edge stops it.
    ///
    /// ```swift
    /// let steps = MenuSessionStep.point(320, 146) + [.frame(16)]
    /// ```
    ///
    /// - Parameters:
    ///   - x: The place across.
    ///   - y: The place down.
    /// - Returns: The two mouse steps.
    static func point(_ x: Int32, _ y: Int32) -> [MenuSessionStep] { [.mouse(x: -1000, y: -1000), .mouse(x: x, y: y)] }

    /// Returns the steps that put the mouse cursor at a place and click the left button there.
    ///
    /// - Parameters:
    ///   - x: The place across.
    ///   - y: The place down.
    /// - Returns: The mouse steps, then the button's press and release.
    static func click(_ x: Int32, _ y: Int32) -> [MenuSessionStep] { point(x, y) + press(.mouse1) }
}
